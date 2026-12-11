import AppKit
import SwiftUI
import FolioAI

/// The AI sidebar (read-only, docs/ai.md §3.3): an `.inspector` beside the open Note. The provider / model picker at
/// the top; the conversation in its own web view; the three ways in (总结, 解释选中文字, a question), send / stop and
/// 「清空」 at the bottom. Stop stays there while a reply streams, even if the provider has just become unusable.
/// Which of them can be used comes from the conversation (`AIStore` mirrors it).
struct AISidebarView: View {
    @Environment(AIStore.self) private var ai
    @Environment(\.openSettings) private var openSettings
    @State private var question = ""

    var body: some View {
        VStack(spacing: 0) {
            if ai.needsSetup {
                setupPrompt
            } else {
                header
                Divider()
                ZStack {
                    AIReplyView(messages: ai.messages) { id in
                        guard let text = ai.text(ofMessage: id) else { return }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    if ai.messages.isEmpty {
                        Text("总结这篇笔记、解释选中的文字，或者在下面直接提问。只会发送这一篇笔记。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(24)
                            .allowsHitTesting(false)
                    }
                }
                notices
                Divider()
                if let problem = ai.providerProblem {
                    providerProblem(problem)
                }
                // Always shown, even when the provider just became unusable: a reply in progress can still be stopped.
                controls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            ModelPicker(openAISettings: openAISettings)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Notices

    @ViewBuilder
    private var notices: some View {
        if ai.usedSelectionOnlyFallback {
            notice("正文过长，只用了选中的文字。", systemImage: "scissors")
        }
        if ai.isNoteChangedSinceSnapshot {
            HStack(alignment: .firstTextBaseline) {
                notice("正文已修改，可清空重新开始。", systemImage: "pencil")
                Button("清空") { ai.clear() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .padding(.trailing, 12)
            }
        }
    }

    private func notice(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
    }

    // MARK: Controls

    /// Sending needs a usable provider; stopping and clearing never do.
    private var canSend: Bool { ai.providerProblem == nil }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("总结") { ai.summarize() }
                    .disabled(!canSend || !ai.canSummarize)
                Button("解释选中文字") { ai.explainSelection() }
                    .disabled(!canSend || !ai.canExplainSelection)
                    .help("在编辑或分栏模式下选中正文里的文字")
                Spacer(minLength: 0)
                if ai.canRetry {
                    Button("重试") { ai.retry() }
                        .disabled(!canSend)
                }
            }
            .controlSize(.small)
            HStack(alignment: .bottom, spacing: 8) {
                TextField("就这篇笔记提问…", text: $question, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1 ... 6)
                    .onSubmit(send)
                    .disabled(!canSend || !ai.canAsk)
                Button {
                    ai.clear()
                } label: {
                    Label("清空", systemImage: "trash")
                }
                .help("清空对话")
                .disabled(ai.messages.isEmpty)
                if ai.isStreaming {
                    Button {
                        ai.stop()
                    } label: {
                        Label("停止", systemImage: "stop.circle.fill")
                    }
                    .help("停止")
                } else {
                    Button(action: send) {
                        Label("发送", systemImage: "arrow.up.circle.fill")
                    }
                    .help("发送")
                    .disabled(!canSend || !ai.canAsk || question.allSatisfy(\.isWhitespace))
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
        }
        .padding(12)
    }

    private func send() {
        if canSend, ai.ask(question) { question = "" }
    }

    private func providerProblem(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(problem, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Button("打开 AI 设置…", action: openAISettings)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 12)
    }

    // MARK: Setup

    private var setupPrompt: some View {
        ContentUnavailableView {
            Label("还没有配置 AI 服务", systemImage: "sparkles")
        } description: {
            Text("在设置里添加一个 Anthropic 或 OpenAI 兼容的服务，填上你自己的 API key，就能在这里总结和解释笔记。")
        } actions: {
            Button("打开 AI 设置…", action: openAISettings)
        }
    }

    private func openAISettings() {
        UserDefaults.standard.set(SettingsView.Tab.ai.rawValue, forKey: SettingsView.tabKey)
        openSettings()
    }
}

/// The provider and model the next message goes to: the global default unless changed here. A change applies from
/// the next message; the conversation so far is sent along.
private struct ModelPicker: View {
    @Environment(AIStore.self) private var ai
    let openAISettings: () -> Void

    var body: some View {
        let configuration = ai.configuration
        let choice = ai.choice
        Menu {
            ForEach(configuration.providers) { provider in
                Section(provider.name) {
                    ForEach(models(of: provider, current: choice), id: \.self) { model in
                        let option = ModelChoice(providerID: provider.id, model: model)
                        Button {
                            ai.choose(option)
                        } label: {
                            if option == choice {
                                Label(model, systemImage: "checkmark")
                            } else {
                                Text(model)
                            }
                        }
                    }
                }
            }
            Divider()
            Button("AI 设置…", action: openAISettings)
        } label: {
            Text(title(choice, in: configuration.providers))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .help("选择这次对话用的服务和模型，从下一条消息起生效")
    }

    /// The entry's default model, the model chosen now, and the common presets for its kind.
    private func models(of provider: ProviderConfig, current: ModelChoice?) -> [String] {
        var models = [provider.defaultModel]
        if let current, current.providerID == provider.id { models.append(current.model) }
        models += provider.kind.modelPresets
        var seen = Set<String>()
        return models.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func title(_ choice: ModelChoice?, in providers: [ProviderConfig]) -> String {
        guard let choice, let provider = providers.first(where: { $0.id == choice.providerID }) else { return "选择模型" }
        return "\(provider.name) · \(choice.model)"
    }
}
