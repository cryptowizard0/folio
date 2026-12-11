import AppKit
import SwiftUI
import FolioCore

/// The Note list as a view-based `NSTableView` (#11). SwiftUI's `List` kept a record per row for all 10,000 Notes
/// of a large Vault (10–15 MB, docs/dev/perf.md); a table makes cell views only for the rows on screen and reuses them.
/// Each cell still draws the SwiftUI `NoteRow`.
///
/// Selection follows `openNoteID`; picking a row (click or arrow keys) calls `store.select`. Notes are dragged out as
/// their path (what a sidebar Notebook accepts), and right-clicking a row shows the Note's actions.
struct NoteTable: NSViewRepresentable {
    let store: AppStore
    let notes: [Note]
    /// What the list shows; a different list starts again at the top.
    let list: SidebarItem
    let showsNotebook: Bool
    let openNoteID: NoteID?

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.style = .inset
        table.headerView = nil
        table.gridStyleMask = .solidHorizontalGridLineMask
        table.usesAutomaticRowHeights = true
        table.rowHeight = 68 // estimate for rows that haven't been on screen yet
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.backgroundColor = .clear
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("note"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        context.coordinator.table = table
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.update(notes: notes, list: list, showsNotebook: showsNotebook, openNoteID: openNoteID)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        let store: AppStore
        weak var table: NSTableView?
        private var notes: [Note] = []
        private var list: SidebarItem?
        private var showsNotebook = false
        /// The width rows are laid out at (see `NoteCell`); nil until the first row is.
        private var contentWidth: CGFloat?
        /// The open Note as of the last update: the table's selection is moved only when this changes, so a row the
        /// user just picked isn't snapped back while its Note loads.
        private var openNoteID: NoteID?
        /// Set when the open Note changes, until its row is selected: a moved Note is shown under its new path
        /// before the refreshed list (with that path) arrives.
        private var isSeekingOpenNote = false
        /// Set while the table is changed from here, so its selection callbacks don't reach the store.
        private var isUpdating = false
        private var isReloadScheduled = false

        init(store: AppStore) { self.store = store }

        func update(notes newNotes: [Note], list newList: SidebarItem, showsNotebook newShowsNotebook: Bool,
                    openNoteID newOpenNoteID: NoteID?) {
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }
            let selected = table.selectedRow >= 0 && table.selectedRow < notes.count ? notes[table.selectedRow].id : nil
            let oldNotes = notes
            notes = newNotes

            if newList != list || newShowsNotebook != showsNotebook {
                list = newList
                showsNotebook = newShowsNotebook
                table.reloadData()
                table.scrollRowToVisible(0)
            } else if oldNotes != newNotes { // same buffer: O(1)
                apply(NoteListChange(from: oldNotes, to: newNotes), to: table, oldNotes: oldNotes)
            }

            if newOpenNoteID != openNoteID {
                openNoteID = newOpenNoteID
                isSeekingOpenNote = true
            }
            let target = isSeekingOpenNote ? openNoteID : selected
            let row = target.flatMap { id in notes.firstIndex { $0.id == id } }
            if let row {
                if table.selectedRow != row { table.selectRowIndexes([row], byExtendingSelection: false) }
                if isSeekingOpenNote { table.scrollRowToVisible(row) }
                isSeekingOpenNote = false
            } else {
                if table.selectedRow >= 0 { table.deselectAll(nil) }
                if openNoteID == nil { isSeekingOpenNote = false }
            }
        }

        private func apply(_ change: NoteListChange, to table: NSTableView, oldNotes: [Note]) {
            switch change {
            case .edits(let removed, let move, let inserted, let changed):
                table.beginUpdates()
                table.removeRows(at: removed, withAnimation: .effectFade)
                if let move { table.moveRow(at: move.from, to: move.to) }
                table.insertRows(at: inserted, withAnimation: .effectFade)
                table.endUpdates()
                if !changed.isEmpty {
                    table.reloadData(forRowIndexes: changed, columnIndexes: [0])
                    table.noteHeightOfRows(withIndexesChanged: changed)
                }
            case .reload:
                reload(table, keepingPositionOf: oldNotes) // a re-sort, or many Notes added or removed at once
            }
        }

        /// Reloads every row, keeping the first visible Note (of `oldNotes`, what the table showed) where it was.
        private func reload(_ table: NSTableView, keepingPositionOf oldNotes: [Note]) {
            let visible = table.rows(in: table.visibleRect)
            let anchor = visible.location < oldNotes.count ? oldNotes[visible.location].id : nil
            let offset = anchor.map { _ in table.visibleRect.minY - table.rect(ofRow: visible.location).minY } ?? 0
            let selected = table.selectedRow >= 0 && table.selectedRow < oldNotes.count ? oldNotes[table.selectedRow].id : nil
            table.reloadData()
            if let anchor, let row = notes.firstIndex(where: { $0.id == anchor }) {
                table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY + offset))
            }
            if let row = selected.flatMap({ id in notes.firstIndex { $0.id == id } }) {
                table.selectRowIndexes([row], byExtendingSelection: false)
            }
        }

        // MARK: Data source and delegate

        func numberOfRows(in tableView: NSTableView) -> Int { notes.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let content = NoteRow(note: notes[row], showsNotebook: showsNotebook)
            if let cell = tableView.makeView(withIdentifier: NoteCell.identifier, owner: nil) as? NoteCell {
                cell.show(content, width: contentWidth)
                return cell
            }
            let cell = NoteCell(row: content, width: contentWidth)
            cell.widthChanged = { [weak self] cell, width in self?.cell(cell, changedWidthTo: width) }
            return cell
        }

        /// A cell is laid out at a width other than the one its row was measured at: the first rows (measured before
        /// any width was known) or the list column was resized. The table measures a row only once, so it is reloaded
        /// (once per pass) for every row to be measured again at the new width.
        private func cell(_ cell: NoteCell, changedWidthTo width: CGFloat) {
            guard width != contentWidth else { return }
            contentWidth = width
            guard !isReloadScheduled else { return }
            isReloadScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let table else { return }
                isReloadScheduled = false
                isUpdating = true
                defer { isUpdating = false }
                reload(table, keepingPositionOf: notes)
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            isSeekingOpenNote = false // the user's pick wins over an open Note whose row hasn't arrived yet
            let row = table.selectedRow
            store.select(row >= 0 && row < notes.count ? notes[row].id : nil)
        }

        /// Dragging a row carries the Note's path, which a sidebar Notebook accepts as a move.
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            notes[row].id.path as NSString
        }

        // MARK: Context menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, table.clickedRow >= 0, table.clickedRow < notes.count else { return }
            let note = notes[table.clickedRow]
            let store = store
            menu.addItem(ActionMenuItem(note.isPinned ? "取消置顶" : "置顶", symbol: note.isPinned ? "pin.slash" : "pin") {
                store.togglePinned(note)
            })
            let move = NSMenuItem(title: "移动到…", action: nil, keyEquivalent: "")
            let notebooks = NSMenu()
            for notebook in store.notebooks where notebook.name != note.notebook {
                notebooks.addItem(ActionMenuItem(notebook.name) { store.move(note.id, to: notebook.name) })
            }
            move.submenu = notebooks
            move.isEnabled = !notebooks.items.isEmpty
            menu.addItem(move)
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("移到废纸篓", symbol: "trash") { store.delete(note.id) })
        }
    }
}

/// How the table gets from one list of Notes to the next: row edits for what a single action does (a Note added,
/// deleted, renamed or edited and moved to the top), otherwise a reload.
enum NoteListChange: Equatable {
    /// Applied in order: remove `removed` (old indexes), move a row (`from`, `to` once removals are done), insert
    /// `inserted` (new indexes); then redraw `changed` (new indexes), whose content changed.
    case edits(removed: IndexSet, move: Move?, inserted: IndexSet, changed: IndexSet)
    case reload

    struct Move: Equatable {
        var from: Int
        var to: Int
    }

    /// More added or removed than this at once (a sync, a Notebook deleted) reloads instead.
    static let maxEdits = 100

    init<Item: Identifiable & Equatable>(from old: [Item], to new: [Item]) {
        let oldIDs = old.map(\.id)
        let newIDs = new.map(\.id)
        let oldSet = Set(oldIDs)
        let newSet = Set(newIDs)
        let removed = IndexSet(oldIDs.indices.filter { !newSet.contains(oldIDs[$0]) })
        let inserted = IndexSet(newIDs.indices.filter { !oldSet.contains(newIDs[$0]) })
        guard removed.count + inserted.count <= Self.maxEdits else {
            self = .reload
            return
        }
        let kept = oldIDs.filter(newSet.contains)
        let target = newIDs.filter(oldSet.contains)
        let move: Move?
        if kept == target {
            move = nil
        } else if let found = Self.singleMove(from: kept, to: target) {
            move = found
        } else {
            self = .reload
            return
        }
        let oldByID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = IndexSet(new.indices.filter { index in oldByID[new[index].id].map { $0 != new[index] } ?? false })
        self = .edits(removed: removed, move: move, inserted: inserted, changed: changed)
    }

    /// The one element whose move turns `old` into `new` (same elements), if there is one.
    private static func singleMove<ID: Equatable>(from old: [ID], to new: [ID]) -> Move? {
        guard let first = old.indices.first(where: { old[$0] != new[$0] }),
              let last = old.indices.last(where: { old[$0] != new[$0] }) else { return nil }
        if new[first] == old[last], new[(first + 1)...last] == old[first..<last] { return Move(from: last, to: first) }
        if new[last] == old[first], new[first..<last] == old[(first + 1)...last] { return Move(from: first, to: last) }
        return nil
    }
}

/// A cell showing one `NoteRow`. Clicks, drags and right-clicks go to the table (which selects, drags and shows the
/// menu); the row's text turns light on the selection's accent colour like other list rows.
final class NoteCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("NoteCell")
    /// Vertical padding; rows line up with their separators like a list row's.
    static let inset: CGFloat = 4
    private let hostingView: NSHostingView<NoteCellContent>
    /// Called when the cell is laid out at a width other than the one its row was measured for.
    var widthChanged: ((NoteCell, CGFloat) -> Void)?

    init(row: NoteRow, width: CGFloat?) {
        hostingView = NSHostingView(rootView: NoteCellContent(row: row, width: width, isEmphasized: false))
        hostingView.sizingOptions = [.intrinsicContentSize]
        super.init(frame: .zero)
        identifier = Self.identifier
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor, constant: Self.inset),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.inset),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ row: NoteRow, width: CGFloat?) {
        hostingView.rootView.row = row
        hostingView.rootView.width = width
    }

    /// The hosting view sizes itself to the row's ideal size, which for unbounded width is a one-line snippet; the
    /// row is given the width it actually has, so its snippet wraps to two lines like a list row's.
    override func layout() {
        super.layout()
        let width = bounds.width
        guard width > 0, abs(width - (hostingView.rootView.width ?? 0)) > 0.5 else { return }
        hostingView.rootView.width = width
        widthChanged?(self, width)
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { hostingView.rootView.isEmphasized = backgroundStyle == .emphasized }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct NoteCellContent: View {
    var row: NoteRow
    var width: CGFloat?
    var isEmphasized: Bool

    var body: some View {
        row
            .frame(width: width, alignment: .leading)
            .foregroundStyle(isEmphasized ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .environment(\.backgroundProminence, isEmphasized ? .increased : .standard)
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func run() { handler() }
}
