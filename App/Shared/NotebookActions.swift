import SwiftUI
import FolioCore

/// A sidebar Notebook row's context menu (rename, delete) and drop target (drag a Note onto it to move it).
/// Inbox can't be renamed or deleted, so it only gets the drop target.
struct NotebookRowActions: ViewModifier {
    @Environment(AppStore.self) private var store
    let notebook: Notebook
    let onRename: () -> Void
    @State private var confirmsDelete = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: String.self) { paths, _ in
                let ids = paths.map(NoteID.init(path:)).filter { id in store.notes.contains { $0.id == id } }
                for id in ids { store.move(id, to: notebook.name) }
                return !ids.isEmpty
            }
            .contextMenu {
                if !notebook.isInbox {
                    Button("重命名…", action: onRename)
                    Button("删除…", role: .destructive) { confirmsDelete = true }
                }
            }
            .confirmationDialog("删除笔记本「\(notebook.name)」？", isPresented: $confirmsDelete) {
                Button("移到废纸篓", role: .destructive) { store.deleteNotebook(notebook.name) }
            } message: {
                Text("其中的所有笔记会一起移到废纸篓，30 天内可以恢复。")
            }
    }
}

/// The "new Notebook" (⌘⇧N) and "rename Notebook" prompts, attached to the sidebar.
struct NotebookPrompts: ViewModifier {
    @Environment(AppStore.self) private var store
    @Binding var renaming: String?
    @State private var draft = ""

    func body(content: Content) -> some View {
        @Bindable var store = store
        content
            .alert("新建笔记本", isPresented: $store.isCreatingNotebook) {
                TextField("名称", text: $draft)
                Button("新建") {
                    store.createNotebook(named: draft)
                    draft = ""
                }
                Button("取消", role: .cancel) { draft = "" }
            } message: {
                Text("笔记本只有一层，不能放进其他笔记本。")
            }
            .alert("重命名笔记本", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("名称", text: $draft)
                Button("重命名") {
                    if let renaming { store.renameNotebook(renaming, to: draft) }
                    renaming = nil
                }
                Button("取消", role: .cancel) { renaming = nil }
            }
            .onChange(of: renaming) { _, name in
                if let name { draft = name }
            }
    }
}
