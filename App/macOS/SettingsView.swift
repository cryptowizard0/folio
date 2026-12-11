import AppKit
import SwiftUI

struct SettingsView: View {
    enum Tab: String {
        case general, ai
    }

    /// The tab shown; the AI sidebar sets it to `.ai` before opening Settings.
    static let tabKey = "settingsTab"
    @AppStorage(tabKey) private var tab = Tab.general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettingsView()
                .tabItem { Label("通用", systemImage: "gearshape") }
                .tag(Tab.general)
            AISettingsView()
                .tabItem { Label("AI", systemImage: "sparkles") }
                .tag(Tab.ai)
        }
    }
}

private struct GeneralSettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage(EditorPreferences.editorFontSizeKey) private var editorFontSize = EditorPreferences.defaultEditorFontSize
    @AppStorage(EditorPreferences.previewFontSizeKey) private var previewFontSize = EditorPreferences.defaultPreviewFontSize

    var body: some View {
        Form {
            Section {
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
            CommandLineSection(vaultURL: store.vaultURL)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize()
    }
}

/// 「命令行与 Agent」: the `folio setup` command for this Folio.app and the current Vault, to paste into Terminal
/// (spec #16, ADR 0002). The sandboxed app only shows and copies it; the unsandboxed `folio` does the setup.
private struct CommandLineSection: View {
    let vaultURL: URL?
    @State private var copied = false

    var body: some View {
        let command = FolioSetupCommand.text(folio: Bundle.main.url(forAuxiliaryExecutable: "folio"), vault: vaultURL)
        Section("命令行与 Agent") {
            VStack(alignment: .leading, spacing: 8) {
                Text("在「终端」里运行这条命令：把 folio 命令加入 PATH，为 Claude Code、Codex、Antigravity 安装 Folio Skill，并把当前 Vault 设为命令行的默认 Vault。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let vaultURL {
                    LabeledContent("当前 Vault") {
                        Text(vaultURL.path(percentEncoded: false))
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
                Text(command)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button(copied ? "已复制" : "复制命令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                        copied = true
                    }
                    .disabled(copied)
                    Spacer()
                }
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// The shell command line for `folio setup`, paths single-quoted.
enum FolioSetupCommand {
    /// - Parameters:
    ///   - folio: the `folio` inside this Folio.app (`Contents/MacOS/folio`); plain `folio` if there isn't one.
    ///   - vault: the Vault to make the default, if one is open.
    static func text(folio: URL?, vault: URL?) -> String {
        var words = [folio.map { quoted($0.path(percentEncoded: false)) } ?? "folio", "setup"]
        if let vault { words += ["--vault", quoted(vault.path(percentEncoded: false))] }
        return words.joined(separator: " ")
    }

    /// `text` in single quotes, safe for zsh and bash (an embedded `'` becomes `'\''`).
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
