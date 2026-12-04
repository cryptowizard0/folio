import SwiftUI
import FolioCore

struct NoteListView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        List(selection: Binding<NoteID?>(
            get: { store.openNote?.id },
            set: { store.select($0) }
        )) {
            ForEach(store.notes) { note in
                NoteRow(note: note, showsNotebook: store.sidebarSelection == .allNotes)
                    .tag(note.id)
                    .draggable(note.id.path)
                    .contextMenu { NoteContextMenu(note: note) }
            }
        }
        .overlay {
            if store.notes.isEmpty {
                ContentUnavailableView("没有笔记", systemImage: "note.text", description: Text("按 ⌘N 新建一篇"))
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem {
                Button("新建笔记", systemImage: "square.and.pencil") { store.createNote() }
                    .help("新建笔记（⌘N）")
            }
            ToolbarItem {
                NoteOrderMenu()
            }
        }
    }

    private var title: String {
        switch store.sidebarSelection {
        case .allNotes: "全部笔记"
        case .notebook(let name): name
        case .trash: "废纸篓"
        case .currentlyReading, .bookshelf: "书架" // not shown: the Bookshelf replaces the Note list
        }
    }
}

struct NoteRow: View {
    let note: Note
    let showsNotebook: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("已置顶")
                }
                Text(note.title)
                    .font(.headline)
                    .lineLimit(1)
            }
            if !note.snippet.isEmpty {
                Text(note.snippet)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(note.modified, format: .dateTime.year().month().day().hour().minute())
                if let location {
                    Label(location, systemImage: "folder")
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }

    /// The sub-folder a Note lives in (and its Notebook, in All notes).
    private var location: String? {
        let parts = (showsNotebook ? [note.notebook] : []) + [note.subpath]
        let path = parts.compactMap { $0 }.joined(separator: "/")
        return path.isEmpty ? nil : path
    }
}
