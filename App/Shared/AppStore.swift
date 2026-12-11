import Foundation
import Observation
import FolioCore

/// What the sidebar has selected.
enum SidebarItem: Hashable {
    case allNotes
    case notebook(String)
    case trash
    /// Ticket #6: the Bookshelf's two views (AppStore+Books.swift, BookshelfView.swift).
    case currentlyReading
    case bookshelf

    /// The Notes listed for this item (the Trash shows Trash items instead; see `trashItems`).
    var scope: NoteScope {
        switch self {
        case .allNotes, .trash, .currentlyReading, .bookshelf: .allNotes
        case .notebook(let name): .notebook(name)
        }
    }
}

/// App-wide UI state. Views read it; every Vault call goes through `worker`.
@MainActor @Observable
final class AppStore {
    enum Phase: Equatable {
        case launching
        /// No usable Vault: first launch, or the remembered folder is gone.
        case needsVault(vaultWasMissing: Bool)
        case ready
    }

    private(set) var phase: Phase = .launching
    private(set) var vaultURL: URL?
    private(set) var notebooks: [Notebook] = []
    private(set) var notes: [Note] = []
    var errorMessage: String?

    var sidebarSelection: SidebarItem = .allNotes {
        didSet { if sidebarSelection != oldValue { sidebarSelectionChanged() } }
    }

    // MARK: Open Note (editor state)

    /// The Note shown in the editor.
    private(set) var openNote: Note?
    /// The editor's current text. Saved 1 s after typing stops, and on switching Notes, focus loss and window close.
    private(set) var body: String = ""
    /// Increments whenever `body` is replaced from disk, telling the editor view to reload its text.
    private(set) var bodyLoadToken = 0
    /// The title field's text; committed (renaming the file) on Return or focus loss.
    var titleDraft: String = ""
    /// Set after creating a Note: the editor puts the cursor in the title field and clears this.
    var wantsTitleFocus = false
    /// How the open Note is shown. New Notes open in Edit; existing ones in the mode last chosen on this Mac.
    private(set) var viewMode: ViewMode = ViewMode.lastChosen
    /// Changes whenever a different Note is opened or the open Note is closed, but not when the open Note is renamed,
    /// moved or reloaded from disk. The AI sidebar's conversation lasts one session (docs/dev/ai.md §3.5).
    private(set) var noteSession = 0

    private(set) var worker: VaultWorker?
    /// Ticket #6: the Bookshelf and the open Book (behaviour in AppStore+Books.swift).
    let shelf = BookshelfState()

    // MARK: Organizing and finding (ticket #4; behaviour in AppStore+Organize.swift)

    /// How every Note list is sorted (Pinned first either way). Device-local preference.
    var noteOrder: NoteOrder = NoteOrder(rawValue: UserDefaults.standard.string(forKey: "noteOrder") ?? "") ?? .modified {
        didSet {
            UserDefaults.standard.set(noteOrder.rawValue, forKey: "noteOrder")
            if noteOrder != oldValue { Task { await reloadLists() } }
        }
    }
    private(set) var trashItems: [TrashItem] = []
    /// Shows the ⌘K search sheet.
    var isSearchPresented = false
    var searchQuery = "" {
        didSet { if searchQuery != oldValue { searchQueryChanged() } }
    }
    var searchResults: SearchResults?
    var searchTask: Task<Void, Never>?
    /// Shows the "new Notebook" prompt (⌘⇧N).
    var isCreatingNotebook = false
    var hasUnsavedEdits = false
    private var autosaveTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    /// Ticket #5 (AppStore+ExternalChanges.swift): the open Vault's watcher, and whether the open Note
    /// is still downloading from iCloud (the editor shows "下载中" and takes no input).
    var watcher: VaultWatcher?
    var openNoteIsDownloading = false
    /// A launch / became-active check for changes is running (AppStore+ExternalChanges.swift).
    var isCheckingForChanges = false
    static let autosaveDelay: Duration = .seconds(1)

    // MARK: - Vault lifecycle

    func launch() {
        switch VaultBookmark.resolve() {
        case .none: phase = .needsVault(vaultWasMissing: false)
        case .missing: phase = .needsVault(vaultWasMissing: true)
        case .found(let url): Task { await open(url) }
        }
    }

    /// Shows the folder picker and switches to the chosen Vault (first launch, missing Vault, or Settings).
    func chooseVault() {
        guard let url = VaultPicker.choose() else { return }
        do {
            try VaultBookmark.save(url)
        } catch {
            report(error, "无法记住这个文件夹")
            return
        }
        Task { await open(url) }
    }

    private func open(_ url: URL) async {
        saveAll()
        worker?.drain()
        stopWatching()
        if let old = vaultURL, old != url { old.stopAccessingSecurityScopedResource() }
        phase = .launching
        closeNote()
        do {
            Signposts.launchStep("opening Vault")
            let worker = try await VaultWorker.open(at: url)
            Signposts.launchStep("Vault opened")
            self.worker = worker
            vaultURL = url
            sidebarSelection = .allNotes
            // Show the old index right away, then catch up with the disk in the background.
            await reloadLists()
            phase = .ready
            DevLaunch.mark("Vault open, lists shown")
            Signposts.readyToEdit()
            startWatching(url)
            _ = try? await worker.run { try $0.purgeExpiredTrash() } // Trash items older than 30 days
            await catchUpWithDisk()
            DevLaunch.mark("launch reconcile done")
        } catch VaultError.vaultMissing {
            phase = .needsVault(vaultWasMissing: true)
        } catch {
            errorMessage = "无法打开 Vault：\(error.localizedDescription)"
            phase = .needsVault(vaultWasMissing: false)
        }
    }

    /// Shows a failed Vault call as "<message>：<reason>"; if the Vault folder has gone away (moved, renamed or
    /// deleted while Folio was running), shows the prompt to pick it again instead.
    func report(_ error: Error, _ message: String) {
        guard case VaultError.vaultMissing = error else {
            errorMessage = "\(message)：\(error.localizedDescription)"
            return
        }
        guard phase == .ready else { return }
        stopWatching()
        closeNote()
        phase = .needsVault(vaultWasMissing: true)
    }

    func reloadLists() async {
        guard let worker else { return }
        let scope = sidebarSelection.scope
        let order = noteOrder
        do {
            let (notebooks, notes, trash) = try await worker.run { vault in
                (try vault.notebooks(), try vault.notes(in: scope, sortedBy: order), try vault.trashItems())
            }
            self.notebooks = notebooks
            self.trashItems = trash
            if scope == sidebarSelection.scope { self.notes = notes }
        } catch {
            report(error, "无法读取列表")
        }
        await reloadBooks()
    }

    private func sidebarSelectionChanged() {
        if let openNote, !Self.note(openNote, belongsTo: sidebarSelection) {
            saveAll()
            closeNote()
        }
        Task { await reloadLists() }
    }

    private static func note(_ note: Note, belongsTo item: SidebarItem) -> Bool {
        switch item {
        case .allNotes: true
        case .notebook(let name): note.notebook == name
        case .trash, .currentlyReading, .bookshelf: false
        }
    }

    // MARK: - Notes

    /// ⌘N: a new Untitled note in the selected Notebook (Inbox from All notes), opened with the cursor in the title field.
    func createNote() {
        guard let worker else { return }
        saveAll()
        let scope = sidebarSelection.scope
        worker.submit({ try $0.createNote(in: scope) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let note):
                notes.insert(note, at: 0)
                show(note, body: "")
                viewMode = .edit
                wantsTitleFocus = true
                Task { await self.reloadLists() }
            case .failure(let error):
                report(error, "无法新建笔记")
            }
        }
    }

    /// Opens a Note from the list, saving the current one first.
    func select(_ id: NoteID?) {
        guard id != openNote?.id else { return }
        saveAll()
        guard let id, let note = notes.first(where: { $0.id == id }), let worker else {
            closeNote()
            return
        }
        loadTask?.cancel()
        Signposts.noteSwitchBegan(to: id)
        // Submitted after the flush above, so it reads what was just saved.
        loadTask = Task {
            do {
                // nil: still downloading from iCloud; shown as "下载中" until the download lands.
                let body = try await loadBody(of: note, from: worker)
                guard !Task.isCancelled else { return }
                viewMode = ViewMode.lastChosen // existing Notes open in the mode last chosen on this Mac
                guard let body else {
                    Signposts.noteSwitchAbandoned()
                    return
                }
                show(note, body: body)
            } catch {
                Signposts.noteSwitchAbandoned()
                report(error, "无法打开笔记")
            }
        }
    }

    /// - Parameter sameNote: The open Note under a new id (renamed or moved), not a different Note.
    func show(_ note: Note, body: String, sameNote: Bool = false) {
        if !sameNote, note.id != openNote?.id { noteSession += 1 }
        openNote = note
        titleDraft = note.title
        self.body = body
        hasUnsavedEdits = false
        openNoteIsDownloading = false
        bodyLoadToken += 1
    }

    func closeNote() {
        autosaveTask?.cancel()
        if openNote != nil { noteSession += 1 }
        openNote = nil
        titleDraft = ""
        body = ""
        hasUnsavedEdits = false
        openNoteIsDownloading = false
        bodyLoadToken += 1
    }

    // MARK: - Editing and autosave

    /// Called by the editor on every edit.
    func bodyDidChange(_ text: String) {
        guard openNote != nil, !openNoteIsDownloading, text != body else { return }
        body = text
        hasUnsavedEdits = true
        autosaveTask?.cancel()
        autosaveTask = Task {
            try? await Task.sleep(for: Self.autosaveDelay)
            guard !Task.isCancelled else { return }
            flush()
        }
    }

    /// Saves unsaved edits now (switching Notes, editor/window/app losing focus, window closing).
    /// The save is enqueued immediately, ahead of anything submitted afterwards.
    func flush() {
        autosaveTask?.cancel()
        guard hasUnsavedEdits, let note = openNote, let worker else { return }
        hasUnsavedEdits = false
        let body = self.body
        worker.submit({ try $0.save(body, to: note.id) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                replaceInList(saved)
                if openNote?.id == saved.id { openNote = saved }
            case .failure(let error):
                // Keep the edits; the next autosave retries (with the current id if a rename happened meanwhile).
                if openNote != nil { hasUnsavedEdits = true }
                report(error, "保存失败")
            }
        }
    }

    /// Commits the title field and saves the body: before switching Notes, and when the window closes
    /// or the app loses focus.
    func saveAll() {
        commitTitle()
        flushReadingPosition()
    }

    /// Saves everything synchronously; for app termination only.
    func saveAllAndWait() {
        saveAll()
        worker?.drain()
    }

    /// Saves the body, then renames the open Note to the title field's text if it changed
    /// (on Return or when the title field loses focus).
    func commitTitle() {
        flush()
        guard let note = openNote, let worker else { return }
        let draft = titleDraft
        guard draft != note.title else { return }
        worker.submit({ try $0.rename(note.id, to: draft) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let renamed):
                if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index] = renamed }
                if openNote?.id == note.id {
                    openNote = renamed
                    titleDraft = renamed.title // shows the sanitized / suffixed title
                }
            case .failure(let error):
                if openNote?.id == note.id { titleDraft = note.title }
                report(error, "无法重命名")
            }
        }
    }

    // MARK: - View mode and Attachments

    /// The user picked a View mode (toolbar or ⌘1 / ⌘2 / ⌘3); remembered for Notes opened later.
    func chooseViewMode(_ mode: ViewMode) {
        viewMode = mode
        ViewMode.lastChosen = mode
    }

    /// Stores pasted or dropped images as Attachments of the open Note; returns the links to insert.
    func addAttachments(_ images: [DroppedImage]) async -> [String] {
        guard let note = openNote, let worker else { return [] }
        do {
            return try await worker.run { vault in
                try images.map { try vault.addAttachment($0.data, fileExtension: $0.fileExtension, to: note.id) }
            }
        } catch {
            report(error, "无法保存图片")
            return []
        }
    }

    private func replaceInList(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index] = note
        if noteOrder == .modified { // just modified → newest, after the Pinned Notes
            notes.sort { ($0.isPinned ? 1 : 0, $0.modified) > ($1.isPinned ? 1 : 0, $1.modified) }
        }
    }
}
