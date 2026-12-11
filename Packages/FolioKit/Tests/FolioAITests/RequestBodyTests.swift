import Foundation
import Testing
import FolioAI

@Suite("请求体：两家协议的兼容性约定")
@MainActor
struct RequestBodyTests {
    @Test("Anthropic：Messages API 的地址、头和流式请求体；没指定最大输出时填安全默认值")
    func anthropicRequest() async throws {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.ask("这周做了什么？")?.value

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let body = transport.bodies[0]
        #expect(body["model"] as? String == "claude-sonnet-4-5")
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_tokens"] as? Int == 4096)
        #expect((body["system"] as? String)?.contains("本周完成了 FolioAI 的设计。") == true)
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages == [["role": "user", "content": "这周做了什么？"]])
    }

    @Test("Anthropic：显式指定的最大输出原样发送")
    func anthropicSendsAnExplicitMaxTokens() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)
        conversation.maxTokens = 1000

        await conversation.ask("问")?.value

        #expect(transport.bodies[0]["max_tokens"] as? Int == 1000)
    }

    @Test("OpenAI 兼容：base URL 后接 chat/completions；system prompt 是第一条消息；不发最大输出，也不附加 stream_options")
    func openAIRequest() async throws {
        let transport = FakeTransport([.sse(Recording.openAI(["好"]))])
        let conversation = openAIConversation(transport)

        await conversation.ask("这周做了什么？")?.value

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.deepseek.com/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = transport.bodies[0]
        #expect(body["model"] as? String == "deepseek-chat")
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_tokens"] == nil)
        #expect(body["max_completion_tokens"] == nil)
        #expect(body["stream_options"] == nil)
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
        #expect(messages[0]["content"]?.contains("本周完成了 FolioAI 的设计。") == true)
        #expect(messages[1]["content"] == "这周做了什么？")
    }

    @Test("OpenAI 兼容：显式指定时才发送最大输出")
    func openAISendsMaxTokensOnlyWhenAsked() async {
        let transport = FakeTransport([.sse(Recording.openAI(["好"]))])
        let conversation = openAIConversation(transport)
        conversation.maxTokens = 1000

        await conversation.ask("问")?.value

        #expect(transport.bodies[0]["max_tokens"] as? Int == 1000)
        #expect(transport.bodies[0]["stream_options"] == nil)
    }

    @Test("OpenAI 兼容：API key 为空时不发 Authorization 头（本地模型）")
    func openAIWithoutAKeySendsNoAuthorization() async throws {
        let transport = FakeTransport([.sse(Recording.openAI(["好"]))])
        let provider = OpenAICompatibleProvider(baseURL: URL(string: "http://localhost:11434/v1")!, apiKey: "",
                                                transport: transport)
        let conversation = Conversation(note: weeklyReport, provider: provider, model: "qwen3")

        await conversation.ask("问")?.value

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(conversation.messages[1].status == .finished(.completed))
    }
}
