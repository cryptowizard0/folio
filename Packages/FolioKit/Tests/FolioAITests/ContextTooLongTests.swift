import Foundation
import Testing
import FolioAI

@Suite("超长：不分块；解释选中文字退到 Title + 选区重试一次，其他情况报对应错误")
@MainActor
struct ContextTooLongTests {
    nonisolated static let anthropicTooLong = FakeTransport.Reply.error(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"prompt is too long: 215000 tokens > 200000 maximum"}}"#)
    nonisolated static let openAITooLong = FakeTransport.Reply.error(400, #"{"error":{"message":"This model's maximum context length is 65536 tokens. However, you requested 80000 tokens. Please reduce the length of the messages.","type":"invalid_request_error","param":null,"code":"invalid_request_error"}}"#)

    @Test("各家的「上下文过长」都认得出来", arguments: [
        anthropicTooLong,
        .error(413, #"{"type":"error","error":{"type":"request_too_large","message":"Request exceeds the maximum allowed number of bytes."}}"#),
    ])
    func anthropicContextTooLongIsRecognised(reply: FakeTransport.Reply) async {
        let conversation = anthropicConversation(FakeTransport([reply]))

        await conversation.summarize()?.value

        #expect(conversation.lastFailure == .noteTooLong)
    }

    @Test("OpenAI 兼容端的「上下文过长」也认得出来", arguments: [
        openAITooLong,
        .error(400, #"{"error":{"message":"too many tokens","code":"context_length_exceeded"}}"#),
        .error(413, "Payload Too Large"),
    ])
    func openAIContextTooLongIsRecognised(reply: FakeTransport.Reply) async {
        let conversation = openAIConversation(FakeTransport([reply]))

        await conversation.summarize()?.value

        #expect(conversation.lastFailure == .noteTooLong)
    }

    @Test("总结和自由提问首轮超长报「Note 太长」，不自动重试")
    func summarizeAndAskReportTheNoteIsTooLong() async {
        let transport = FakeTransport([Self.anthropicTooLong, Self.anthropicTooLong])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        #expect(conversation.lastFailure == .noteTooLong)
        await conversation.ask("这篇讲了什么？")?.value
        #expect(conversation.lastFailure == .noteTooLong)

        #expect(transport.requests.count == 2)
        #expect(!conversation.usedSelectionOnlyFallback)
    }

    @Test("解释选中文字首轮超长：自动改用 Title + 选区重试一次，并记下退路")
    func explainingFallsBackToTheSelection() async throws {
        let transport = FakeTransport([Self.anthropicTooLong, .sse(Recording.anthropic(["FolioAI 是……"]))])
        let conversation = anthropicConversation(transport)
        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")

        await conversation.explainSelection()?.value

        #expect(transport.requests.count == 2)
        let retry = transport.sent(1)
        #expect(retry.system.contains("Title: 周报\nNotebook: 工作\n\n<<<SELECTION>>>FolioAI<<<END SELECTION>>>"))
        #expect(!retry.system.contains("下周开始实现"))
        #expect(retry.messages == transport.sent(0).messages)
        #expect(conversation.usedSelectionOnlyFallback)
        #expect(conversation.messages.count == 2)
        #expect(conversation.messages[1].text == "FolioAI 是……")
        #expect(conversation.messages[1].status == .finished(.completed))
    }

    @Test("退路之后的追问沿用 Title + 选区，不再发正文")
    func followUpsAfterTheFallbackKeepIt() async {
        let transport = FakeTransport([Self.openAITooLong, .sse(Recording.openAI(["解释"])), .sse(Recording.openAI(["再解释"]))])
        let conversation = openAIConversation(transport)
        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")

        await conversation.explainSelection()?.value
        await conversation.ask("举个例子")?.value

        let system = (transport.bodies[2]["messages"] as? [[String: String]])?.first?["content"]
        #expect(system == (transport.bodies[1]["messages"] as? [[String: String]])?.first?["content"])
        #expect(system?.contains("下周开始实现") == false)
        #expect(conversation.usedSelectionOnlyFallback)
    }

    @Test("退路只重试一次：Title + 选区也超长时报「Note 太长」")
    func theFallbackIsTriedOnlyOnce() async {
        let transport = FakeTransport([Self.anthropicTooLong, Self.anthropicTooLong])
        let conversation = anthropicConversation(transport)
        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")

        await conversation.explainSelection()?.value

        #expect(transport.requests.count == 2)
        #expect(conversation.lastFailure == .noteTooLong)
    }

    @Test("多轮累积超长报「对话过长」，解释选中文字也不再走退路")
    func aLongConversationIsReportedAsSuch() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["总结"])), Self.anthropicTooLong, Self.anthropicTooLong])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        await conversation.ask("再详细点")?.value
        #expect(conversation.lastFailure == .conversationTooLong)

        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")
        await conversation.explainSelection()?.value
        #expect(conversation.lastFailure == .conversationTooLong)
        #expect(transport.requests.count == 3)
        #expect(!conversation.usedSelectionOnlyFallback)
    }

    @Test("清空后重新开始，退路的记录也清掉")
    func clearingForgetsTheFallback() async {
        let transport = FakeTransport([Self.anthropicTooLong, .sse(Recording.anthropic(["解释"]))])
        let conversation = anthropicConversation(transport)
        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")

        await conversation.explainSelection()?.value
        #expect(conversation.usedSelectionOnlyFallback)
        conversation.clear()

        #expect(!conversation.usedSelectionOnlyFallback)
    }
}
