import Foundation
import Testing
import FolioAI

@Suite("模型列表：向服务商要它提供的模型")
@MainActor
struct ModelListTests {
    let anthropic = ProviderConfig(name: "Anthropic", kind: .anthropic, defaultModel: "claude-sonnet-5-5")
    let openAI = ProviderConfig(name: "OpenAI", kind: .openAICompatible, baseURL: "https://api.openai.com/v1",
                                defaultModel: "gpt-5-mini")

    @Test("OpenAI 兼容：GET base URL 后接 models，带 Bearer key；按字母排序、去重，不认识的字段不管")
    func openAIList() async throws {
        let transport = FakeTransport([.json(#"""
        {"object":"list","data":[
          {"id":"gpt-5-mini","object":"model","created":1754425777,"owned_by":"system"},
          {"id":"dall-e-3","object":"model","created":1698785189,"owned_by":"system","permission":[]},
          {"id":"gpt-5","object":"model","created":1754425777,"owned_by":"system"},
          {"id":"gpt-5","object":"model","created":1754425777,"owned_by":"system"}
        ]}
        """#)])

        let models = try await ModelList.fetch(openAI, apiKey: "sk-openai", transport: transport)

        #expect(models == ["dall-e-3", "gpt-5", "gpt-5-mini"])
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/models")
        #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer sk-openai")
        #expect(request.httpBody == nil)
    }

    @Test("OpenAI 兼容：本地模型不填 key 就不发 Authorization；DeepSeek 不带 /v1 的地址照样接 models")
    func openAIWithoutKey() async throws {
        let ollama = ProviderConfig(name: "Ollama", kind: .openAICompatible, baseURL: "http://localhost:11434/v1/",
                                    defaultModel: "")
        let deepSeek = ProviderConfig(name: "DeepSeek", kind: .openAICompatible, baseURL: "https://api.deepseek.com",
                                      defaultModel: "deepseek-chat")
        let transport = FakeTransport([
            .json(#"{"object":"list","data":[{"id":"qwen3:8b","object":"model","created":1,"owned_by":"library"}]}"#),
            .json(#"{"object":"list","data":[{"id":"deepseek-reasoner","object":"model","owned_by":"deepseek"},{"id":"deepseek-chat","object":"model","owned_by":"deepseek"}]}"#),
        ])

        #expect(try await ModelList.fetch(ollama, apiKey: nil, transport: transport) == ["qwen3:8b"])
        #expect(try await ModelList.fetch(deepSeek, apiKey: "sk-ds", transport: transport)
            == ["deepseek-chat", "deepseek-reasoner"])

        #expect(transport.requests[0].url?.absoluteString == "http://localhost:11434/v1/models")
        #expect(transport.requests[0].value(forHTTPHeaderField: "authorization") == nil)
        #expect(transport.requests[1].url?.absoluteString == "https://api.deepseek.com/models")
    }

    @Test("Anthropic：GET /v1/models，带 x-api-key 和 anthropic-version；保持服务端的顺序（新的在前）")
    func anthropicList() async throws {
        let transport = FakeTransport([.json(#"""
        {"data":[
          {"type":"model","id":"claude-opus-5-5","display_name":"Claude Opus 5.5","created_at":"2026-11-24T00:00:00Z"},
          {"type":"model","id":"claude-sonnet-5-5","display_name":"Claude Sonnet 5.5","created_at":"2026-09-29T00:00:00Z"},
          {"type":"model","id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5","created_at":"2026-10-15T00:00:00Z"}
        ],"has_more":false,"first_id":"claude-opus-5-5","last_id":"claude-haiku-5-5"}
        """#)])

        let models = try await ModelList.fetch(anthropic, apiKey: "sk-ant-123", transport: transport)

        #expect(models == ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models?limit=1000")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-123")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
    }

    @Test("Anthropic：has_more 时用 last_id 作 after_id 接着翻页；网关地址多写的 /v1 不会重复")
    func anthropicPages() async throws {
        var gateway = anthropic
        gateway.baseURL = "https://gateway.example.com/anthropic/v1/"
        let transport = FakeTransport([
            .json(#"{"data":[{"type":"model","id":"claude-opus-5-5"},{"type":"model","id":"claude-sonnet-5-5"}],"has_more":true,"first_id":"claude-opus-5-5","last_id":"claude-sonnet-5-5"}"#),
            .json(#"{"data":[{"type":"model","id":"claude-haiku-5-5"}],"has_more":false,"first_id":"claude-haiku-5-5","last_id":"claude-haiku-5-5"}"#),
        ])

        let models = try await ModelList.fetch(gateway, apiKey: "sk-ant-123", transport: transport)

        #expect(models == ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])
        #expect(transport.requests.map { $0.url?.absoluteString } == [
            "https://gateway.example.com/anthropic/v1/models?limit=1000",
            "https://gateway.example.com/anthropic/v1/models?limit=1000&after_id=claude-sonnet-5-5",
        ])
        #expect(transport.requests.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == "sk-ant-123" })
    }

    @Test("服务商一个模型都没列出时得到空列表", arguments: [
        (ProviderConfig.Kind.openAICompatible, #"{"object":"list","data":[]}"#),
        (.anthropic, #"{"data":[],"has_more":false,"first_id":null,"last_id":null}"#),
    ])
    func emptyList(kind: ProviderConfig.Kind, body: String) async throws {
        let config = kind == .anthropic ? anthropic : openAI

        #expect(try await ModelList.fetch(config, apiKey: "sk", transport: FakeTransport([.json(body)])) == [])
    }

    @Test("失败映射到和对话一样的错误，所以能给用户看同样的提示", arguments: [
        (FakeTransport.Reply.error(401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
         LLMError.unauthorized),
        (.error(429, #"{"error":{"message":"Rate limit reached","type":"requests","code":"rate_limit_exceeded"}}"#,
                headers: ["Retry-After": "20"]),
         .rateLimited(retryAfter: 20)),
        (.failure(URLError(.cannotConnectToHost)), .network(URLError(.cannotConnectToHost))),
        (.error(500, #"{"error":{"message":"Internal server error","type":"api_error"}}"#),
         .server(status: 500, message: "Internal server error")),
        (.error(404, "404 page not found"), .server(status: 404, message: "404 page not found")),
    ])
    func failures(reply: FakeTransport.Reply, expected: LLMError) async {
        for config in [anthropic, openAI] {
            await #expect(throws: expected) {
                try await ModelList.fetch(config, apiKey: "sk", transport: FakeTransport([reply]))
            }
        }
        #expect(userMessage(for: expected) == expected.userMessage)
    }

    @Test("返回的不是模型列表（HTML、缺 data、坏 JSON）时报 invalidResponse", arguments: [
        "<html><body>Welcome to nginx!</body></html>", #"{"object":"list"}"#, #"{"data":[{"id":"gpt-5""#,
        #"{"data":[{"object":"model"}]}"#,
    ])
    func malformed(body: String) async {
        for config in [anthropic, openAI] {
            await #expect {
                try await ModelList.fetch(config, apiKey: "sk", transport: FakeTransport([.json(body)]))
            } throws: { error in
                if case LLMError.invalidResponse = error { true } else { false }
            }
        }
    }

    @Test("条目缺 key 或地址不对时不发请求；还没填默认模型不要紧", arguments: [
        (ProviderConfig(name: "A", kind: .anthropic, defaultModel: ""), "", ProviderConfigError.missingAPIKey),
        (ProviderConfig(name: "O", kind: .openAICompatible, defaultModel: ""), "sk", .missingBaseURL),
        (ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "http://example.com/v1", defaultModel: ""), "sk",
         .insecureBaseURL),
    ])
    func incompleteEntries(config: ProviderConfig, apiKey: String, expected: ProviderConfigError) async throws {
        let transport = FakeTransport([])

        await #expect(throws: expected) { try await ModelList.fetch(config, apiKey: apiKey, transport: transport) }
        #expect(transport.requests.isEmpty)

        var anthropicWithoutModel = anthropic
        anthropicWithoutModel.defaultModel = ""
        let ok = FakeTransport([.json(#"{"data":[{"id":"claude-opus-5-5"}],"has_more":false}"#)])
        #expect(try await ModelList.fetch(anthropicWithoutModel, apiKey: "sk", transport: ok) == ["claude-opus-5-5"])
    }
}
