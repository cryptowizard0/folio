import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage(EditorPreferences.editorFontSizeKey) private var editorFontSize = EditorPreferences.defaultEditorFontSize
    @AppStorage(EditorPreferences.previewFontSizeKey) private var previewFontSize = EditorPreferences.defaultPreviewFontSize

    var body: some View {
        Form {
            LabeledContent("Vault") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.vaultURL?.path(percentEncoded: false) ?? "未选择")
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Button("更换 Vault…") { store.chooseVault() }
                }
            }
            Stepper(value: $editorFontSize, in: EditorPreferences.fontSizeRange, step: 1) {
                LabeledContent("编辑器字号", value: "\(Int(editorFontSize)) pt")
            }
            Stepper(value: $previewFontSize, in: EditorPreferences.fontSizeRange, step: 1) {
                LabeledContent("预览字号", value: "\(Int(previewFontSize)) pt")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize()
    }
}
