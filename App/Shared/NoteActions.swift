import SwiftUI
import FolioCore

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
