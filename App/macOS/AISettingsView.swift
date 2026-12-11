import SwiftUI
import FolioAI

/// Settings › AI (docs/ai.md §3.2, §3.6): the provider entries, the global default, and "Test connection".
/// An entry is edited as a draft and stored on 「保存」; the connection test uses the draft, so it can be tried first.
struct AISettingsView: View {
    @Environment(AIConfiguration.self) private var ai
    /// The entry being edited: a saved one, or a new one not saved yet.
    @State private var editing: Draft?

    struct Draft: Equatable {
        var config: ProviderConfig
        var apiKey: String
        var isNew: Bool
    }

    var body: some View {
        Form {
            Section {
                if ai.providers.isEmpty {
                    Text("还没有模型服务。添加一个，填上模型 ID 和 API key，就能在笔记旁边用 AI 总结、解释和提问。")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(ai.providers) { provider in
                    ProviderRow(provider: provider, isDefault: ai.defaultChoice?.providerID == provider.id,
                                isSelected: editing?.config.id == provider.id) {
                        edit(provider)
                    }
                }
                Menu("添加模型服务") {
                    ForEach(ProviderConfig.Kind.allCases, id: \.self) { kind in
                        Button(kind.displayName) { add(kind) }
                    }
                }
                .fixedSize()
            } header: {
                Text("模型服务")
            } footer: {
                Text("API key 只保存在这台 Mac 上，不同步，也不会写进 Vault。用 AI 时，App 只把你手动发出的那一次请求里的当前笔记发给所选的服务。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let editing {
                ProviderEditor(draft: editing, close: { self.editing = nil }, onSaved: { self.editing = $0 })
                    .id(editing.config.id) // a fresh editor (and connection test) per entry
            }

            if !ai.providers.isEmpty {
                DefaultModelSection()
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .frame(minHeight: 420)
        .onChange(of: ai.providers) {
            // The entry being edited was removed.
            if let editing, !editing.isNew, ai.settings.provider(editing.config.id) == nil { self.editing = nil }
        }
    }

    private func edit(_ provider: ProviderConfig) {
        let key = (try? ai.settings.apiKey(for: provider.id)) ?? ""   // a key that can't be read shows as empty
        editing = Draft(config: provider, apiKey: key, isNew: false)
    }

    private func add(_ kind: ProviderConfig.Kind) {
        let config = ProviderConfig(name: kind.displayName, kind: kind, defaultModel: kind.modelPresets.first ?? "")
        editing = Draft(config: config, apiKey: "", isNew: true)
    }
}

private struct ProviderRow: View {
    let provider: ProviderConfig
    let isDefault: Bool
    let isSelected: Bool
    let edit: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.name.isEmpty ? provider.kind.displayName : provider.name)
                    if isDefault {
                        Text("默认")
                            .font(.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text("\(provider.kind.displayName) · \(provider.defaultModel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("编辑", action: edit)
                .disabled(isSelected)
        }
    }
}

/// One entry's fields, 「测试连接」, 「删除」 and 「保存」.
private struct ProviderEditor: View {
    @Environment(AIConfiguration.self) private var ai
    @State private var draft: AISettingsView.Draft
    @State private var test = ConnectionTestState.idle
    @State private var testTask: Task<Void, Never>?
    @State private var saveError: String?
    @State private var isConfirmingDelete = false
    let saved: AISettingsView.Draft
    let close: () -> Void
    let onSaved: (AISettingsView.Draft) -> Void

    enum ConnectionTestState: Equatable {
        case idle, running, succeeded
        case failed(String)
    }

    init(draft: AISettingsView.Draft, close: @escaping () -> Void, onSaved: @escaping (AISettingsView.Draft) -> Void) {
        _draft = State(initialValue: draft)
        saved = draft
        self.close = close
        self.onSaved = onSaved
    }

    var body: some View {
        Section(draft.isNew ? "新的模型服务" : "编辑「\(saved.config.name)」") {
            TextField("名称", text: $draft.config.name, prompt: Text(draft.config.kind.displayName))
            Picker("类型", selection: $draft.config.kind) {
                ForEach(ProviderConfig.Kind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Base URL", text: $draft.config.baseURL, prompt: Text(draft.config.kind.baseURLPlaceholder))
                    .autocorrectionDisabled()
                Text(baseURLHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ModelField(title: "默认模型", model: $draft.config.defaultModel, presets: draft.config.kind.modelPresets)
            VStack(alignment: .leading, spacing: 4) {
                SecureField("API key", text: $draft.apiKey,
                            prompt: Text(draft.config.kind.requiresAPIKey ? "必填" : "可以留空（本地模型）"))
                    .autocorrectionDisabled()
            }

            HStack(spacing: 8) {
                Button("测试连接", action: runTest)
                    .disabled(test == .running)
                testStatus
                Spacer()
            }

            HStack {
                if !draft.isNew {
                    Button("删除…", role: .destructive) { isConfirmingDelete = true }
                }
                Spacer()
                if let problem {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button(draft.isNew ? "取消" : "关闭") {
                    testTask?.cancel()
                    close()
                }
                Button("保存", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isDirty || problem != nil)
            }
            if let saveError {
                Text(saveError).font(.caption).foregroundStyle(.red)
            }
        }
        .onChange(of: draft) {
            testTask?.cancel()
            test = .idle
        }
        .onDisappear { testTask?.cancel() }
        .confirmationDialog("删除「\(saved.config.name)」？", isPresented: $isConfirmingDelete) {
            Button("删除", role: .destructive, action: delete)
        } message: {
            Text("它的 API key 也会从这台 Mac 上删除。")
        }
    }

    private var baseURLHelp: String {
        let kind = draft.config.kind
        return kind.requiresBaseURL
            ? "写到版本路径为止，例如 https://api.deepseek.com/v1、https://openrouter.ai/api/v1；本机模型可以用 http://localhost:11434/v1。"
            : "留空即使用 \(kind.displayName) 官方地址。"
    }

    @ViewBuilder private var testStatus: some View {
        switch test {
        case .idle:
            EmptyView()
        case .running:
            ProgressView().controlSize(.small)
            Text("正在连接…").foregroundStyle(.secondary)
        case .succeeded:
            Label("连接成功", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case let .failed(message):
            Label {
                Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    private var isDirty: Bool { draft.isNew || draft != saved }

    private var problem: String? {
        draft.config.problem(apiKey: draft.apiKey).map { userMessage(for: $0) }
    }

    private func runTest() {
        testTask?.cancel()
        test = .running
        let (config, key) = (draft.config, draft.apiKey)
        testTask = Task {
            do {
                try await ConnectionTest.run(config, apiKey: key)
                test = .succeeded
            } catch is CancellationError {
                // A newer test, an edit, or closing the editor replaced this one.
            } catch {
                test = .failed(userMessage(for: error))
            }
        }
    }

    private func save() {
        var config = draft.config
        config.name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.name.isEmpty { config.name = config.kind.displayName }
        config.baseURL = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        config.defaultModel = config.defaultModel.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try ai.settings.save(config, apiKey: draft.apiKey)
            saveError = nil
            let saved = AISettingsView.Draft(
                config: config, apiKey: draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines), isNew: false)
            draft = saved
            onSaved(saved)
        } catch {
            saveError = "没能保存：\(error.localizedDescription)"
        }
    }

    private func delete() {
        testTask?.cancel()
        do {
            try ai.settings.remove(saved.config.id)
            close()
        } catch {
            saveError = "没能删除：\(error.localizedDescription)"
        }
    }
}

/// Settings › AI › 默认模型: the provider and model a new conversation starts with.
private struct DefaultModelSection: View {
    @Environment(AIConfiguration.self) private var ai
    @State private var model = ""

    var body: some View {
        let choice = ai.defaultChoice
        Section("默认模型") {
            Picker("模型服务", selection: Binding(
                get: { choice?.providerID },
                set: { id in
                    guard let id, let provider = ai.settings.provider(id) else { return }
                    ai.settings.setDefault(ModelChoice(providerID: id, model: provider.defaultModel))
                })) {
                ForEach(ai.providers) { provider in
                    Text(provider.name).tag(UUID?.some(provider.id))
                }
            }
            if let choice, let provider = ai.settings.provider(choice.providerID) {
                ModelField(title: "模型", model: $model, presets: provider.kind.modelPresets, onCommit: {
                    ai.settings.setDefault(ModelChoice(providerID: choice.providerID, model: model))
                })
            }
        }
        .onAppear { model = ai.defaultChoice?.model ?? "" }
        .onChange(of: ai.defaultChoice) { model = ai.defaultChoice?.model ?? "" }
    }
}

/// A model ID typed by hand, with common presets in a menu next to it.
private struct ModelField: View {
    let title: String
    @Binding var model: String
    let presets: [String]
    /// Called when the field loses focus or Return is pressed, and when a preset is picked. `nil`: the binding is all.
    var onCommit: (() -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(title, text: $model, prompt: Text(presets.first ?? ""))
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit { onCommit?() }
                .onChange(of: isFocused) { if !isFocused { onCommit?() } }
            Menu {
                ForEach(presets, id: \.self) { preset in
                    Button(preset) {
                        model = preset
                        onCommit?()
                    }
                }
            } label: {
                Image(systemName: "list.bullet")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("常用模型")
        }
    }
}
