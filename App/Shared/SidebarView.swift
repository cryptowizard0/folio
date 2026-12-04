import SwiftUI
import FolioCore

struct SidebarView: View {
    @Environment(AppStore.self) private var store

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
                }
            }
        }
        .listStyle(.sidebar)
    }
}
