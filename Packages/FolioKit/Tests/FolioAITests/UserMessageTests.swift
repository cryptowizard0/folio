import Foundation
import Testing
import FolioAI

@Suite("错误提示：用能看懂的话告诉用户出了什么问题")
struct UserMessageTests {
    @Test("key 无效")
    func unauthorized() {
        #expect(userMessage(for: LLMError.unauthorized) == "API key 无效，或者没有权限使用这个模型。")
    }

    @Test("限流：有建议的重试时间就带上", arguments: [
        (nil, "请求太频繁，被服务商限流了，请稍后再试。"),
        (20, "请求太频繁，被服务商限流了，请 20 秒后再试。"),
        (0.4, "请求太频繁，被服务商限流了，请 1 秒后再试。"),
        (90, "请求太频繁，被服务商限流了，请 2 分钟后再试。"),
    ] as [(TimeInterval?, String)])
    func rateLimited(retryAfter: TimeInterval?, expected: String) {
        #expect(userMessage(for: LLMError.rateLimited(retryAfter: retryAfter)) == expected)
    }

    @Test("网络不通：按原因说清楚", arguments: [
        (URLError.Code.notConnectedToInternet, "网络不通：这台 Mac 没有连上网络。"),
        (.timedOut, "网络不通：连接服务超时了。"),
        (.cannotFindHost, "网络不通：找不到服务器，请检查 base URL。"),
        (.cannotConnectToHost, "网络不通：连不上服务器，请检查 base URL 和端口；本地模型要先启动。"),
        (.secureConnectionFailed, "网络不通：无法和服务器建立安全连接。"),
        (.appTransportSecurityRequiresSecureConnection, "这个地址需要用 https://。"),
    ])
    func network(code: URLError.Code, expected: String) {
        #expect(userMessage(for: LLMError.network(URLError(code))) == expected)
    }

    @Test("服务端错误带上状态码和服务端的说明；404 提示检查 base URL 和模型 ID")
    func server() {
        #expect(userMessage(for: LLMError.server(status: 529, message: "Overloaded"))
            == "服务端出错（HTTP 529）：Overloaded")
        #expect(userMessage(for: LLMError.server(status: 404, message: "model: claude-x not found"))
            == "服务端返回 404，找不到这个接口或模型，请检查 base URL 和模型 ID。（model: claude-x not found）")
    }

    @Test("服务端的说明太长时截断")
    func longServerMessage() {
        let message = userMessage(for: LLMError.server(status: 502, message: String(repeating: "x", count: 1000)))

        #expect(message.count < 300)
        #expect(message.hasSuffix("…"))
    }

    @Test("响应无法识别时提示检查 base URL")
    func invalidResponse() {
        #expect(userMessage(for: LLMError.invalidResponse("malformed JSON"))
            == "服务返回的内容无法识别，请检查 base URL 是否指向 Anthropic 或 OpenAI 兼容的接口。")
    }

    @Test("上下文过长；侧栏的两种超长各有说法")
    func tooLong() {
        #expect(userMessage(for: LLMError.contextTooLong) == "内容超出了模型的上下文长度。")
        #expect(userMessage(for: ConversationError.noteTooLong) == "这篇 Note 太长，超出了模型的上下文长度。")
        #expect(userMessage(for: ConversationError.conversationTooLong) == "对话过长，请清空后重试。")
        #expect(userMessage(for: ConversationError.provider(.unauthorized)) == "API key 无效，或者没有权限使用这个模型。")
    }

    @Test("条目没填好时说缺什么", arguments: [
        (ProviderConfigError.missingBaseURL, "请填写 base URL。"),
        (.invalidBaseURL, "base URL 不是有效的地址，应该以 https:// 开头。"),
        (.insecureBaseURL, "只有本机（localhost）的地址可以用 http://，其他地址请用 https://。"),
        (.missingAPIKey, "请填写 API key。"),
        (.missingModel, "请填写模型 ID。"),
        (.unknownProvider, "这个 Provider 已被删除，请在设置里重新选择。"),
    ])
    func configProblems(problem: ProviderConfigError, expected: String) {
        #expect(userMessage(for: problem) == expected)
    }
}
