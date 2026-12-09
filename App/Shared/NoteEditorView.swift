import SwiftUI
import FolioCore

/// Title field above the body, shown in the current View mode: the Markdown editor, the preview, or both side
/// by side. The title is committed (file renamed) only on Return or focus loss.
struct NoteEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(PreviewController.self) private var preview
    @AppStorage(EditorPreferences.editorFontSizeKey) private var editorFontSize = EditorPreferences.defaultEditorFontSize
    @AppStorage(EditorPreferences.previewFontSizeKey) private var previewFontSize = EditorPreferences.defaultPreviewFontSize
    @FocusState private var titleFocused: Bool
    @State private var themes = ProtoThemeStore.shared // PROTOTYPE

    var body: some View {
        @Bindable var store = store
        Group {
            if let note = store.openNote {
                VStack(spacing: 0) {
                    TextField("标题", text: $store.titleDraft)
                        .textFieldStyle(.plain)
                        .font(themes.theme.titleFont)
                        .tracking(themes.theme.titleTracking)
                        .foregroundStyle(Color(nsColor: themes.theme.text))
                        .focused($titleFocused)
                        .onSubmit { store.commitTitle() }
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                        .padding(.bottom, 10)
                    Divider().opacity(themes.theme == .native ? 1 : 0.4)
                    content
                }
                .background(Color(nsColor: themes.theme.editorBackground ?? .textBackgroundColor))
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("视图模式", selection: Binding(get: { store.viewMode }, set: { store.chooseViewMode($0) })) {
                    ForEach(ViewMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .help("\(mode.title)（⌘\(mode.shortcut)）")
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(store.openNote == nil)
            }
        }
        // Keep the long-lived preview in step: immediately on opening a Note or showing the preview,
        // 300 ms after typing stops in split mode.
        .onChange(of: store.bodyLoadToken, initial: true) { refreshPreview() }
        .onChange(of: store.viewMode) { _, mode in
            if mode != .split { preview.stopScrollSync() }
            refreshPreview()
        }
        .onChange(of: store.body) {
            guard store.viewMode == .split, let note = store.openNote else { return }
            preview.showSoon(store.body, of: note.id, vaultRoot: store.vaultURL)
        }
        .onChange(of: previewFontSize, initial: true) { _, size in preview.setFontSize(size) }
        .onChange(of: themes.theme, initial: true) { _, theme in preview.setProtoCSS(theme.previewCSS) }
    }

    /// Editor and preview side by side; each view keeps its identity across mode switches.
    private var content: some View {
        HStack(spacing: 0) {
            if store.viewMode.showsEditor {
                PlainTextEditor(
                    text: store.body,
                    loadToken: store.bodyLoadToken,
                    fontSize: editorFontSize,
                    onChange: { store.bodyDidChange($0) },
                    onEndEditing: { store.flush() },
                    onAttachImages: { await store.addAttachments($0) },
                    onScroll: store.viewMode == .split ? { preview.scrollToLine($0, lineCount: $1) } : nil,
                    onLoaded: { if let note = store.openNote { Signposts.noteShown(note.id, in: "editor") } },
                    theme: themes.theme
                )
                .frame(maxWidth: .infinity)
            }
            if store.viewMode == .split {
                Divider()
            }
            if store.viewMode.showsPreview {
                PreviewView(controller: preview)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func refreshPreview() {
        guard let note = store.openNote else {
            preview.clear()
            return
        }
        guard store.viewMode.showsPreview else { return }
        preview.show(store.body, of: note.id, vaultRoot: store.vaultURL)
    }
}
