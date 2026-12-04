import SwiftUI
import FolioCore

struct SidebarView: View {
    @Environment(AppStore.self) private var store
    @State private var renamingNotebook: String?

    var body: some View {
        @Bindable var store = store
        List(selection: Binding<SidebarItem?>(
            get: { store.sidebarSelection },
            set: { if let item = $0 { store.sidebarSelection = item } }
        )) {
            Label("全部笔记", systemImage: "note.text")
                .tag(SidebarItem.allNotes)
            Section("笔记本") {
                ForEach(store.notebooks) { notebook in
                    Label(notebook.name, systemImage: notebook.isInbox ? "tray" : "book.closed")
                        .tag(SidebarItem.notebook(notebook.name))
                        .modifier(NotebookRowActions(notebook: notebook) { renamingNotebook = notebook.name })
                }
            }
            Section("书架") {
                Label("正在读", systemImage: "book")
                    .tag(SidebarItem.currentlyReading)
                Label("全部书籍", systemImage: "books.vertical")
                    .tag(SidebarItem.bookshelf)
            }
            Label("废纸篓", systemImage: "trash")
                .tag(SidebarItem.trash)
        }
        .listStyle(.sidebar)
        .modifier(NotebookPrompts(renaming: $renamingNotebook))
        .toolbar {
            ToolbarItem {
                Button("新建笔记本", systemImage: "folder.badge.plus") { store.isCreatingNotebook = true }
                    .help("新建笔记本（⌘⇧N）")
            }
        }
    }
}
