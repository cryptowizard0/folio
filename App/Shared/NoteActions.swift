import SwiftUI
import FolioCore

/// A Note row's context menu: Pinned, "移动到…", delete (to the Trash).
struct NoteContextMenu: View {
    @Environment(AppStore.self) private var store
    let note: Note

    var body: some View {
        Button(note.isPinned ? "取消置顶" : "置顶", systemImage: note.isPinned ? "pin.slash" : "pin") {
            store.togglePinned(note)
        }
        Menu("移动到…") {
            ForEach(store.notebooks.filter { $0.name != note.notebook }) { notebook in
                Button(notebook.name) { store.move(note.id, to: notebook.name) }
            }
        }
        Divider()
        Button("移到废纸篓", systemImage: "trash", role: .destructive) { store.delete(note.id) }
    }
}

/// The list's sort choice: by modification time or by Title. Applies to every list; remembered on this Mac.
struct NoteOrderMenu: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Menu("排序", systemImage: "arrow.up.arrow.down") {
            Picker("排序", selection: $store.noteOrder) {
                Text("按修改时间").tag(NoteOrder.modified)
                Text("按标题").tag(NoteOrder.title)
            }
            .pickerStyle(.inline)
        }
        .help("排序方式（置顶的笔记总在最前）")
    }
}
