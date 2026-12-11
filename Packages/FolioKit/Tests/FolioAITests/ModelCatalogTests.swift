import Foundation
import Testing
import FolioAI

@Suite("模型列表缓存：设置页和侧栏共用，只在内存里")
@MainActor
struct ModelCatalogTests {
    let settings: ProviderSettings
    let anthropic = ProviderConfig(name: "Anthropic", kind: .anthropic, defaultModel: "claude-sonnet-5-5")

    init() throws {
        let suite = "ModelCatalogTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        settings = ProviderSettings(
            defaults: defaults, keys: FileAPIKeyStore(directory: FileManager.default.temporaryDirectory.appending(path: suite)))
        try settings.save(anthropic, apiKey: "sk-ant-123")
    }

    static func anthropicList(_ ids: String...) -> FakeTransport.Reply {
        .json(#"{"data":["# + ids.map { #"{"type":"model","id":"\#($0)"}"# }.joined(separator: ",") + #"],"has_more":false}"#)
    }

    @Test("第一次要列表时去取，之后直接用缓存，不再发请求")
    func loadsOnceThenCaches() async {
        let transport = FakeTransport([Self.anthropicList("claude-opus-5-5", "claude-sonnet-5-5")])
        let catalog = ModelCatalog(settings: settings, transport: transport)
        #expect(catalog.entry(for: anthropic.id) == nil)

        await catalog.load(anthropic.id)?.value

        #expect(catalog.entry(for: anthropic.id)
            == ModelCatalog.Entry(models: ["claude-opus-5-5", "claude-sonnet-5-5"], isLoading: false, errorMessage: nil))
        #expect(catalog.load(anthropic.id) == nil)
        #expect(transport.requests.count == 1)
    }

    @Test("改了名字或默认模型，缓存还在；改了 key、base URL 或类型，或者删掉条目，缓存作废")
    func invalidation() async throws {
        let transport = FakeTransport((0 ..< 4).map { _ in Self.anthropicList("claude-opus-5-5") })
        let catalog = ModelCatalog(settings: settings, transport: transport)
        func reload() async {
            await catalog.load(anthropic.id)?.value
            #expect(catalog.entry(for: anthropic.id)?.models == ["claude-opus-5-5"])
        }
        await reload()

        var renamed = anthropic
        renamed.name = "Claude"
        renamed.defaultModel = "claude-opus-5-5"
        try settings.save(renamed, apiKey: "sk-ant-123")
        catalog.settingsChanged()
        #expect(catalog.entry(for: anthropic.id)?.models == ["claude-opus-5-5"])

        try settings.save(renamed, apiKey: "sk-ant-456")
        catalog.settingsChanged()
        #expect(catalog.entry(for: anthropic.id) == nil)
        await reload()

        var gateway = renamed
        gateway.baseURL = "https://gateway.example.com/anthropic"
        try settings.save(gateway, apiKey: "sk-ant-456")
        catalog.settingsChanged()
        #expect(catalog.entry(for: anthropic.id) == nil)
        await reload()

        var otherKind = gateway
        otherKind.kind = .openAICompatible
        try settings.save(otherKind, apiKey: "sk-ant-456")
        catalog.settingsChanged()
        #expect(catalog.entry(for: anthropic.id) == nil)

        try settings.save(gateway, apiKey: "sk-ant-456")
        await reload()
        try settings.remove(anthropic.id)
        catalog.settingsChanged()
        #expect(catalog.entry(for: anthropic.id) == nil)
        #expect(transport.requests.count == 4)
    }

    @Test("取的时候标着正在加载；失败了给出能看懂的原因，重试成功后清掉；刷新失败时保留上次的列表")
    func loadingAndFailure() async {
        let slow = LiveBody()
        let transport = FakeTransport([
            .live(slow),
            .error(401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
            Self.anthropicList("claude-opus-5-5"),
            .failure(URLError(.notConnectedToInternet)),
        ])
        let catalog = ModelCatalog(settings: settings, transport: transport)

        let first = catalog.load(anthropic.id)
        #expect(catalog.entry(for: anthropic.id) == ModelCatalog.Entry(models: nil, isLoading: true, errorMessage: nil))
        #expect(catalog.load(anthropic.id) == nil) // already on its way
        slow.send(#"{"data":[],"has_more":false}"#)
        slow.finish()
        await first?.value
        #expect(catalog.entry(for: anthropic.id)?.models == [])

        await catalog.load(anthropic.id, force: true)?.value
        #expect(catalog.entry(for: anthropic.id)
            == ModelCatalog.Entry(models: [], isLoading: false, errorMessage: LLMError.unauthorized.userMessage))

        await catalog.load(anthropic.id, force: true)?.value
        #expect(catalog.entry(for: anthropic.id)
            == ModelCatalog.Entry(models: ["claude-opus-5-5"], isLoading: false, errorMessage: nil))

        await catalog.load(anthropic.id, force: true)?.value
        let offline = LLMError.network(URLError(.notConnectedToInternet)).userMessage
        #expect(catalog.entry(for: anthropic.id)
            == ModelCatalog.Entry(models: ["claude-opus-5-5"], isLoading: false, errorMessage: offline))
    }

    @Test("条目改了之后，之前发出的请求即使回来了也不写进缓存")
    func staleFetchIsDropped() async throws {
        let slow = LiveBody()
        let transport = FakeTransport([.live(slow)])
        let catalog = ModelCatalog(settings: settings, transport: transport)
        let fetch = catalog.load(anthropic.id)

        try settings.save(anthropic, apiKey: "sk-ant-new")
        catalog.settingsChanged()
        slow.send(#"{"data":[{"type":"model","id":"claude-opus-5-5"}],"has_more":false}"#)
        slow.finish()
        await fetch?.value

        #expect(catalog.entry(for: anthropic.id) == nil)
    }

    @Test("新加的条目还没有默认模型时，第一次取到列表就把第一个模型填上；已有默认模型的不动")
    func fillsTheFirstModel() async throws {
        let deepSeek = ProviderConfig(name: "DeepSeek", kind: .openAICompatible, baseURL: "https://api.deepseek.com",
                                      defaultModel: "")
        try settings.save(deepSeek, apiKey: "sk-ds")
        let transport = FakeTransport([
            .json(#"{"object":"list","data":[{"id":"deepseek-reasoner"},{"id":"deepseek-chat"}]}"#),
            Self.anthropicList("claude-opus-5-5"),
        ])
        let catalog = ModelCatalog(settings: settings, transport: transport)

        await catalog.load(deepSeek.id)?.value
        await catalog.load(anthropic.id)?.value

        #expect(settings.provider(deepSeek.id)?.defaultModel == "deepseek-chat")
        #expect(try settings.apiKey(for: deepSeek.id) == "sk-ds")
        #expect(settings.provider(anthropic.id)?.defaultModel == "claude-sonnet-5-5")
        #expect(catalog.entry(for: deepSeek.id)?.models == ["deepseek-chat", "deepseek-reasoner"])
    }
}
