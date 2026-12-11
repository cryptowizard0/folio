import Foundation
import Testing
import FolioAI

@Suite("测试连接：用设置页填的条目发一个最小请求")
@MainActor
struct ConnectionTestTests {
    let anthropic = ProviderConfig(name: "Anthropic", kind: .anthropic, defaultModel: "claude-sonnet-5-5")
    let openAI = ProviderConfig(name: "OpenAI", kind: .openAICompatible, baseURL: "https://api.openai.com/v1",
                                defaultModel: "gpt-5-mini")

    @Test("Anthropic：默认地址、带上 key、用默认模型，收到回复就算连通")
    func anthropicSucceeds() async throws {
        let transport = FakeTransport([.sse(Recording.anthropic(["OK"]))])

        try await ConnectionTest.run(anthropic, apiKey: "sk-ant-123", transport: transport)

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-123")
        #expect(transport.bodies[0]["model"] as? String == "claude-sonnet-5-5")
        #expect((transport.bodies[0]["messages"] as? [Any])?.count == 1)
    }

    @Test("Anthropic：base URL 可以自定义，多写了 /v1 也不会拼成 /v1/v1")
    func anthropicBaseURL() async throws {
        var proxy = anthropic
        proxy.baseURL = "https://gateway.example.com/anthropic/v1/"
        let transport = FakeTransport([.sse(Recording.anthropic(["OK"]))])

        try await ConnectionTest.run(proxy, apiKey: "sk-ant-123", transport: transport)

        #expect(transport.requests.first?.url?.absoluteString == "https://gateway.example.com/anthropic/v1/messages")
    }

    @Test("OpenAI 兼容：base URL 带版本路径，只接 chat/completions；末尾的斜杠不影响")
    func openAISucceeds() async throws {
        var withSlash = openAI
        withSlash.baseURL = " https://api.openai.com/v1/ "
        let transport = FakeTransport([.sse(Recording.openAI(["OK"]))])

        try await ConnectionTest.run(withSlash, apiKey: "sk-openai", transport: transport)

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer sk-openai")
        #expect(transport.bodies[0]["model"] as? String == "gpt-5-mini")
        #expect(transport.bodies[0]["max_tokens"] == nil)
    }

    @Test("OpenAI 兼容：指向 localhost 的本地模型可以不填 key，用明文 HTTP")
    func localModel() async throws {
        let ollama = ProviderConfig(name: "Ollama", kind: .openAICompatible, baseURL: "http://localhost:11434/v1",
                                    defaultModel: "qwen3")
        let transport = FakeTransport([.sse(Recording.openAI(["OK"]))])

        try await ConnectionTest.run(ollama, apiKey: nil, transport: transport)

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "authorization") == nil)
    }

    @Test("可以测试另一个模型 ID，不必是默认模型")
    func otherModel() async throws {
        let transport = FakeTransport([.sse(Recording.anthropic(["OK"]))])

        try await ConnectionTest.run(anthropic, apiKey: "sk-ant-123", model: "claude-opus-5-5", transport: transport)

        #expect(transport.bodies[0]["model"] as? String == "claude-opus-5-5")
    }

    @Test("收到第一段回复就结束，不等模型写完，请求随之断开")
    func stopsAtTheFirstReply() async throws {
        let body = LiveBody()
        let transport = FakeTransport([.live(body)])
        body.send("data: " + #"{"choices":[{"index":0,"delta":{"content":"O"},"finish_reason":null}]}"# + "\n\n")

        try await ConnectionTest.run(openAI, apiKey: "sk-openai", transport: transport)

        await eventually { body.wasTerminated }
    }

    @Test("失败时抛出对应的错误", arguments: [
        (FakeTransport.Reply.error(401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
         LLMError.unauthorized),
        (.error(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#, headers: ["retry-after": "30"]),
         .rateLimited(retryAfter: 30)),
        (.failure(URLError(.notConnectedToInternet)), .network(URLError(.notConnectedToInternet))),
        (.error(500, #"{"type":"error","error":{"type":"api_error","message":"Internal server error"}}"#),
         .server(status: 500, message: "Internal server error")),
    ])
    func failures(reply: FakeTransport.Reply, expected: LLMError) async {
        await #expect(throws: expected) {
            try await ConnectionTest.run(anthropic, apiKey: "sk-ant-123", transport: FakeTransport([reply]))
        }
    }

    @Test("条目填得不完整时不发请求，直接说缺什么", arguments: [
        (ProviderConfig(name: "A", kind: .anthropic, defaultModel: "claude-sonnet-5-5"), "", ProviderConfigError.missingAPIKey),
        (ProviderConfig(name: "A", kind: .anthropic, defaultModel: " "), "sk", .missingModel),
        (ProviderConfig(name: "O", kind: .openAICompatible, defaultModel: "gpt-5"), "sk", .missingBaseURL),
        (ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "api.openai.com/v1", defaultModel: "gpt-5"), "sk", .invalidBaseURL),
        (ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "ftp://example.com/v1", defaultModel: "gpt-5"), "sk", .invalidBaseURL),
        (ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "http://192.168.1.20:11434/v1", defaultModel: "qwen3"), "", .insecureBaseURL),
        (ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "http://example.com/v1", defaultModel: "gpt-5"), "sk", .insecureBaseURL),
    ])
    func incompleteEntries(config: ProviderConfig, apiKey: String, expected: ProviderConfigError) async {
        let transport = FakeTransport([])

        await #expect(throws: expected) {
            try await ConnectionTest.run(config, apiKey: apiKey, transport: transport)
        }
        #expect(transport.requests.isEmpty)
        #expect(config.problem(apiKey: apiKey) == expected)
    }

    @Test("本机回环地址都允许明文 HTTP", arguments: [
        "http://localhost:1234/v1", "http://127.0.0.1:8080/v1", "http://[::1]:11434/v1",
    ])
    func loopback(baseURL: String) {
        let config = ProviderConfig(name: "Local", kind: .openAICompatible, baseURL: baseURL, defaultModel: "m")

        #expect(config.problem(apiKey: "") == nil)
    }

    @Test("侧栏按 Provider 的 id 拿到能用的 Provider：读出存着的 key")
    func providerFromSettings() async throws {
        let suite = "ConnectionTestTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ProviderSettings(
            defaults: defaults, keys: FileAPIKeyStore(directory: FileManager.default.temporaryDirectory.appending(path: suite)))
        try settings.save(anthropic, apiKey: "sk-ant-saved")
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])

        let provider = try settings.makeProvider(anthropic.id, transport: transport)
        for try await _ in provider.stream(ChatRequest(model: "claude-sonnet-5-5", system: "", messages: [.user("hi")])) {}

        #expect(transport.requests.first?.value(forHTTPHeaderField: "x-api-key") == "sk-ant-saved")
        #expect(throws: ProviderConfigError.unknownProvider) { try settings.makeProvider(UUID(), transport: transport) }
    }
}
