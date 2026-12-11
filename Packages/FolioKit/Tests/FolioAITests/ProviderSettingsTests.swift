import Foundation
import Testing
import FolioAI

@Suite("Provider 列表和全局默认：存在本机 UserDefaults")
@MainActor
struct ProviderSettingsTests {
    let defaults: UserDefaults
    let keys: FileAPIKeyStore

    init() {
        let suite = "ProviderSettingsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        keys = FileAPIKeyStore(directory: FileManager.default.temporaryDirectory.appending(path: suite))
    }

    /// The settings as the app sees them after a relaunch.
    func relaunched() -> ProviderSettings { ProviderSettings(defaults: defaults, keys: keys) }

    let anthropic = ProviderConfig(name: "Anthropic", kind: .anthropic, defaultModel: "claude-sonnet-5-5")
    let deepSeek = ProviderConfig(name: "DeepSeek", kind: .openAICompatible, baseURL: "https://api.deepseek.com/v1",
                                  defaultModel: "deepseek-chat")

    @Test("一开始没有 Provider，也没有可用的默认")
    func emptyAtFirst() {
        let settings = relaunched()

        #expect(settings.providers.isEmpty)
        #expect(settings.defaultChoice == nil)
    }

    @Test("新增、修改的 Provider 条目和 key 重启后都还在，顺序不变")
    func persistsAcrossLaunches() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")
        try settings.save(deepSeek, apiKey: "sk-ds-456")
        var renamed = anthropic
        renamed.name = "Claude"
        renamed.defaultModel = "claude-opus-5-5"
        try settings.save(renamed, apiKey: "sk-ant-789")

        let reopened = relaunched()

        #expect(reopened.providers == [renamed, deepSeek])
        #expect(try reopened.apiKey(for: anthropic.id) == "sk-ant-789")
        #expect(try reopened.apiKey(for: deepSeek.id) == "sk-ds-456")
    }

    @Test("OpenAI 兼容类型的 key 可以留空")
    func emptyKey() throws {
        let local = ProviderConfig(name: "Ollama", kind: .openAICompatible, baseURL: "http://localhost:11434/v1",
                                   defaultModel: "qwen3")
        let settings = relaunched()

        try settings.save(local, apiKey: "")

        #expect(relaunched().providers == [local])
        #expect(try settings.apiKey(for: local.id) == nil)
    }

    @Test("删除 Provider 条目时同时删除它的 API key")
    func removingDeletesTheKey() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")
        try settings.save(deepSeek, apiKey: "sk-ds-456")

        try settings.remove(anthropic.id)

        #expect(relaunched().providers == [deepSeek])
        #expect(try keys.key(for: anthropic.id) == nil)
        #expect(try keys.key(for: deepSeek.id) == "sk-ds-456")
    }

    @Test("全局默认（Provider + 模型）重启后还在")
    func defaultPersists() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")
        try settings.save(deepSeek, apiKey: "sk-ds-456")

        settings.setDefault(ModelChoice(providerID: deepSeek.id, model: "deepseek-reasoner"))

        #expect(relaunched().defaultChoice == ModelChoice(providerID: deepSeek.id, model: "deepseek-reasoner"))
    }

    @Test("没选全局默认时，用第一个 Provider 和它的默认模型")
    func defaultFallsBackToTheFirstProvider() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")
        try settings.save(deepSeek, apiKey: "sk-ds-456")

        #expect(settings.defaultChoice == ModelChoice(providerID: anthropic.id, model: "claude-sonnet-5-5"))
    }

    @Test("删除默认的 Provider 后，默认落到剩下的第一个；全删光就没有默认")
    func removingTheDefaultProvider() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")
        try settings.save(deepSeek, apiKey: "sk-ds-456")
        settings.setDefault(ModelChoice(providerID: anthropic.id, model: "claude-opus-5-5"))

        try settings.remove(anthropic.id)
        #expect(relaunched().defaultChoice == ModelChoice(providerID: deepSeek.id, model: "deepseek-chat"))

        try settings.remove(deepSeek.id)
        #expect(relaunched().defaultChoice == nil)
    }

    @Test("默认模型留空时，用这个 Provider 的默认模型")
    func defaultWithoutAModel() throws {
        let settings = relaunched()
        try settings.save(anthropic, apiKey: "sk-ant-123")

        settings.setDefault(ModelChoice(providerID: anthropic.id, model: " "))

        #expect(settings.defaultChoice == ModelChoice(providerID: anthropic.id, model: "claude-sonnet-5-5"))
    }

    @Test("每次变化都通知调用方")
    func reportsChanges() throws {
        let settings = relaunched()
        var changes = 0
        settings.onChange = { changes += 1 }

        try settings.save(anthropic, apiKey: "sk-ant-123")
        settings.setDefault(ModelChoice(providerID: anthropic.id, model: "claude-opus-5-5"))
        try settings.remove(anthropic.id)

        #expect(changes == 3)
    }
}
