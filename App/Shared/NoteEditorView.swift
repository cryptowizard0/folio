import SwiftUI
import FolioCore

/// Title field above a plain-text body editor. The title is committed (file renamed) only on Return or focus loss.
struct NoteEditorView: View {
    @Environment(AppStore.self) private var store
    @FocusState private var titleFocused: Bool

    var body: some View {
        @Bindable var store = store
        if let note = store.openNote {
            VStack(spacing: 0) {
                TextField("标题", text: $store.titleDraft)
                    .textFieldStyle(.plain)
                    .font(.title2.bold())
                    .focused($titleFocused)
                    .onSubmit { store.commitTitle() }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                Divider()
                PlainTextEditor(
                    text: store.body,
                    loadToken: store.bodyLoadToken,
                    onChange: { store.bodyDidChange($0) },
                    onEndEditing: { store.flush() }
                )
            }
            .navigationTitle(note.notebook ?? "全部笔记")
            .overlay { if store.openNoteIsDownloading { DownloadingNoteView() } }
            .onChange(of: titleFocused) { _, focused in
                if !focused { store.commitTitle() }
            }
            .onChange(of: store.wantsTitleFocus, initial: true) { _, wants in
                if wants {
                    titleFocused = true
                    store.wantsTitleFocus = false
                }
            }
        } else {
            ContentUnavailableView("未选择笔记", systemImage: "square.and.pencil", description: Text("从列表中选择一篇笔记，或按 ⌘N 新建"))
        }
    }
}
