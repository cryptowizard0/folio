import Foundation
import Testing
import FolioAI

extension Conversation {
    /// The last reply's failure, if it failed.
    var lastFailure: ConversationError? {
        if case let .failed(error)? = messages.last?.status { error } else { nil }
    }

    var lastReplyIsInvalidResponse: Bool {
        if case .provider(.invalidResponse)? = lastFailure { true } else { false }
    }
}

@Suite("错误：各家的错误码和畸形响应映射到同一组错误类型")
@MainActor
struct ErrorTests {
    // MARK: Anthropic

    @Test("Anthropic：401 / 403 是未授权", arguments: [
        (401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
        (403, #"{"type":"error","error":{"type":"permission_error","message":"Your API key does not have permission to use the specified resource."}}"#),
    ])
    func anthropicUnauthorized(status: Int, body: String) async {
        let conversation = anthropicConversation(FakeTransport([.error(status, body)]))

        await conversation.ask("问")?.value

        #expect(conversation.lastFailure == .provider(.unauthorized))
    }

    @Test("Anthropic：429 是被限流，带上 retry-after 建议的间隔")
    func anthropicRateLimited() async {
        let body = #"{"type":"error","error":{"type":"rate_limit_error","message":"Number of request tokens has exceeded your per-minute rate limit"}}"#
        let conversation = anthropicConversation(FakeTransport([.error(429, body, headers: ["Retry-After": "20"])]))

        await conversation.ask("问")?.value

        #expect(conversation.lastFailure == .provider(.rateLimited(retryAfter: 20)))
    }

    @Test("Anthropic：529 过载和其他服务端错误带状态码和消息")
    func anthropicServerErrors() async {
        let overloaded = #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        let transport = FakeTransport([.error(529, overloaded), .error(502, "<html>Bad Gateway</html>")])
        let conversation = anthropicConversation(transport)

        await conversation.ask("问")?.value
        #expect(conversation.lastFailure == .provider(.server(status: 529, message: "Overloaded")))

        await conversation.ask("再问")?.value
        #expect(conversation.lastFailure == .provider(.server(status: 502, message: "<html>Bad Gateway</html>")))
    }

    @Test("Anthropic：流到一半收到 error 事件，已收到的部分保留，消息标为出错")
    func anthropicErrorEventMidStream() async {
        let body = Recording.anthropic(["前半段"]).components(separatedBy: "event: content_block_stop")[0]
            + "event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}\n\n"
        let conversation = anthropicConversation(FakeTransport([.sse(body)]))

        await conversation.summarize()?.value

        #expect(conversation.messages[1].text == "前半段")
        #expect(conversation.lastFailure == .provider(.server(status: 529, message: "Overloaded")))
    }

    // MARK: OpenAI-compatible

    @Test("OpenAI 兼容：401 是未授权，429 是被限流（没有 retry-after 就不带间隔）")
    func openAIUnauthorizedAndRateLimited() async {
        let unauthorized = #"{"error":{"message":"Incorrect API key provided: sk-test.","type":"invalid_request_error","param":null,"code":"invalid_api_key"}}"#
        let limited = #"{"error":{"message":"Rate limit reached for gpt-4o-mini","type":"requests","param":null,"code":"rate_limit_exceeded"}}"#
        let transport = FakeTransport([.error(401, unauthorized), .error(429, limited)])
        let conversation = openAIConversation(transport)

        await conversation.ask("问")?.value
        #expect(conversation.lastFailure == .provider(.unauthorized))

        await conversation.ask("再问")?.value
        #expect(conversation.lastFailure == .provider(.rateLimited(retryAfter: nil)))
    }

    @Test("OpenAI 兼容：其他错误带状态码和消息，error 是字符串的网关也认")
    func openAIServerErrors() async {
        let badModel = #"{"error":{"message":"Model Not Exist","type":"invalid_request_error","param":null,"code":"invalid_request_error"}}"#
        let transport = FakeTransport([.error(400, badModel), .error(503, #"{"error":"Service Unavailable"}"#)])
        let conversation = openAIConversation(transport)

        await conversation.ask("问")?.value
        #expect(conversation.lastFailure == .provider(.server(status: 400, message: "Model Not Exist")))

        await conversation.ask("再问")?.value
        #expect(conversation.lastFailure == .provider(.server(status: 503, message: "Service Unavailable")))
    }

    @Test("OpenAI 兼容：流里的 error 对象映射成对应的错误")
    func openAIErrorObjectMidStream() async {
        let body = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"一半\"},\"finish_reason\":null}]}\n\n"
            + "data: {\"error\":{\"message\":\"Provider returned error\",\"code\":502}}\n\n"
        let conversation = openAIConversation(FakeTransport([.sse(body)]))

        await conversation.ask("问")?.value

        #expect(conversation.messages[1].text == "一半")
        #expect(conversation.lastFailure == .provider(.server(status: 502, message: "Provider returned error")))
    }

    // MARK: Both

    @Test("请求没得到响应是网络错误")
    func noResponseIsANetworkError() async {
        let offline = URLError(.notConnectedToInternet)
        let anthropic = anthropicConversation(FakeTransport([.failure(offline)]))
        let openAI = openAIConversation(FakeTransport([.failure(offline)]))

        await anthropic.ask("问")?.value
        await openAI.ask("问")?.value

        #expect(anthropic.lastFailure == .provider(.network(offline)))
        #expect(openAI.lastFailure == .provider(.network(offline)))
    }

    @Test("data 里不是 JSON 是响应无效")
    func malformedJSONIsAnInvalidResponse() async {
        let anthropic = anthropicConversation(FakeTransport([.sse("event: message_start\ndata: {\"type\":\"message_start\",\n\n")]))
        let openAI = openAIConversation(FakeTransport([.sse("data: {\"choices\": [oops]}\n\n")]))

        await anthropic.ask("问")?.value
        await openAI.ask("问")?.value

        #expect(anthropic.lastReplyIsInvalidResponse)
        #expect(openAI.lastReplyIsInvalidResponse)
    }

    @Test("流没有正常收尾就断了是响应无效，已收到的部分保留")
    func aTruncatedStreamIsAnInvalidResponse() async {
        let anthropicBody = Recording.anthropic(["写到一半"]).components(separatedBy: "event: message_delta")[0]
        let openAIBody = Recording.openAI(["写到一半"]).components(separatedBy: "data: {\"id\":\"chatcmpl-9x\",\"object\":\"chat.completion.chunk\",\"created\":1733900000,\"model\":\"gpt-4o-mini\",\"choices\":[{\"index\":0,\"delta\":{},")[0]
        let anthropic = anthropicConversation(FakeTransport([.sse(anthropicBody)]))
        let openAI = openAIConversation(FakeTransport([.sse(openAIBody)]))

        await anthropic.ask("问")?.value
        await openAI.ask("问")?.value

        #expect(anthropic.messages[1].text == "写到一半")
        #expect(anthropic.lastReplyIsInvalidResponse)
        #expect(openAI.messages[1].text == "写到一半")
        #expect(openAI.lastReplyIsInvalidResponse)
    }

    @Test("200 但不是 SSE（比如网关返回的网页）是响应无效")
    func aNonSSEBodyIsAnInvalidResponse() async {
        let html = FakeTransport.Reply.response(status: 200, headers: ["content-type": "text/html"],
                                                body: "<html><body>Captive portal</body></html>", chunkSize: 64)
        let anthropic = anthropicConversation(FakeTransport([html]))
        let openAI = openAIConversation(FakeTransport([html]))

        await anthropic.ask("问")?.value
        await openAI.ask("问")?.value

        #expect(anthropic.lastReplyIsInvalidResponse)
        #expect(openAI.lastReplyIsInvalidResponse)
    }

    @Test("出错的回复不进后续请求的历史，追问照常可用")
    func aFailedExchangeIsLeftOutOfTheHistory() async throws {
        let transport = FakeTransport([.failure(URLError(.timedOut)), .sse(Recording.openAI(["好的"]))])
        let conversation = openAIConversation(transport)

        await conversation.ask("第一问")?.value
        #expect(conversation.canAsk)
        await conversation.ask("第二问")?.value

        let messages = try #require(transport.bodies[1]["messages"] as? [[String: String]])
        #expect(messages.dropFirst().map { $0["content"] } == ["第二问"])
        #expect(conversation.messages[3].status == .finished(.completed))
    }

    @Test("重试：去掉出错的回复，把同一个问题再发一次")
    func retryResendsTheFailedQuestion() async throws {
        let transport = FakeTransport([.error(429, "{}"), .sse(Recording.anthropic(["总结如下"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        #expect(conversation.canRetry)
        await conversation.retry()?.value

        #expect(conversation.messages.map(\.text) == [conversation.messages[0].text, "总结如下"])
        #expect(conversation.messages[0].kind == .summarize)
        #expect(conversation.messages[1].status == .finished(.completed))
        #expect(transport.bodies[0]["messages"] as? [[String: String]] == transport.bodies[1]["messages"] as? [[String: String]])
    }

    @Test("最后一条回复没出错时不能重试")
    func retryNeedsAFailedReply() async {
        let conversation = anthropicConversation(FakeTransport([.sse(Recording.anthropic(["好"]))]))

        #expect(!conversation.canRetry)
        #expect(conversation.retry() == nil)
        await conversation.ask("问")?.value
        #expect(!conversation.canRetry)
        #expect(conversation.retry() == nil)
    }

    @Test("Note 在下载时不能重试")
    func retryNeedsTheNote() async {
        let transport = FakeTransport([.error(500, "{}")])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        conversation.isDownloading = true

        #expect(!conversation.canRetry)
        #expect(conversation.retry() == nil)
        #expect(transport.requests.count == 1)
    }
}
