import Foundation
import Testing
import FolioAI

@Suite("入口可用性：下载中、空正文、没有选区、流式输出期间")
@MainActor
struct AvailabilityTests {
    @Test("有正文有选区时三个入口都可用")
    func everythingIsAvailableWithABodyAndASelection() {
        let conversation = anthropicConversation(FakeTransport([]))
        conversation.selection = NSRange(location: 0, length: 2)

        #expect(conversation.canSummarize)
        #expect(conversation.canExplainSelection)
        #expect(conversation.canAsk)
    }

    @Test("Note 还在下载时全部不可用，也不发请求")
    func nothingIsAvailableWhileDownloading() {
        let transport = FakeTransport([])
        let conversation = anthropicConversation(transport)
        conversation.selection = NSRange(location: 0, length: 2)
        conversation.isDownloading = true

        #expect(!conversation.canSummarize)
        #expect(!conversation.canExplainSelection)
        #expect(!conversation.canAsk)
        #expect(conversation.summarize() == nil)
        #expect(conversation.explainSelection() == nil)
        #expect(conversation.ask("问") == nil)
        #expect(transport.requests.isEmpty)
        #expect(conversation.messages.isEmpty)
    }

    @Test("正文为空或只有空白时只有自由提问可用", arguments: ["", "  \n\t\n "])
    func onlyAskingIsAvailableForABlankBody(body: String) async {
        let transport = FakeTransport([.sse(Recording.anthropic(["可以这样开头……"]))])
        let conversation = anthropicConversation(transport, note: NoteContext(title: "新想法", notebook: nil, body: body))
        conversation.selection = NSRange(location: 0, length: (body as NSString).length)

        #expect(!conversation.canSummarize)
        #expect(!conversation.canExplainSelection)
        #expect(conversation.canAsk)
        #expect(conversation.summarize() == nil)

        await conversation.ask("这个标题下可以写些什么？")?.value
        #expect(conversation.messages[1].status == .finished(.completed))
    }

    @Test("没有选区、选区只有空白或选区超出正文时，解释不可用", arguments: [
        nil, NSRange(location: 5, length: 0), NSRange(location: 5, length: 1), NSRange(location: 900, length: 3),
    ] as [NSRange?])
    func explainingNeedsASelection(selection: NSRange?) {
        let conversation = anthropicConversation(FakeTransport([]),
                                                 note: NoteContext(title: "t", notebook: nil, body: "第一句话。 第二句话。"))
        conversation.selection = selection

        #expect(!conversation.canExplainSelection)
        #expect(conversation.explainSelection() == nil)
        #expect(conversation.canSummarize)
    }

    @Test("Preview 模式（没有编辑器）下解释不可用，即使编辑器里还留着选区；总结和自由提问照常")
    func explainingNeedsTheEditor() {
        let transport = FakeTransport([])
        let conversation = anthropicConversation(transport)
        conversation.selection = NSRange(location: 0, length: 2)
        conversation.showsEditor = false

        #expect(!conversation.canExplainSelection)
        #expect(conversation.explainSelection() == nil)
        #expect(transport.requests.isEmpty)
        #expect(conversation.canSummarize)
        #expect(conversation.canAsk)

        conversation.showsEditor = true
        #expect(conversation.canExplainSelection)
    }

    @Test("空白的问题不发送")
    func aBlankQuestionIsNotSent() {
        let transport = FakeTransport([])
        let conversation = anthropicConversation(transport)

        #expect(conversation.ask("  \n") == nil)
        #expect(transport.requests.isEmpty)
    }

    @Test("流式输出期间所有入口和追问都不可用，结束后恢复")
    func nothingIsAvailableWhileStreaming() async {
        let body = LiveBody()
        let conversation = anthropicConversation(FakeTransport([.live(body)]))
        conversation.selection = NSRange(location: 0, length: 2)

        let task = conversation.summarize()
        #expect(conversation.isStreaming)
        #expect(!conversation.canSummarize)
        #expect(!conversation.canExplainSelection)
        #expect(!conversation.canAsk)
        #expect(conversation.ask("插一句") == nil)

        body.send(Recording.anthropic(["好了"]))
        body.finish()
        await task?.value

        #expect(!conversation.isStreaming)
        #expect(conversation.canSummarize)
        #expect(conversation.canExplainSelection)
        #expect(conversation.canAsk)
    }
}

@Suite("停止：保留已收到的部分，标为已停止")
@MainActor
struct StopTests {
    private static let firstPart = "event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"usage\":{\"input_tokens\":9}}}\n\n"
        + "event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n"
        + "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"第一部分\"}}\n\n"

    @Test("点停止：部分回复留在对话里，标为已停止，底层请求被终止")
    func stoppingKeepsThePartialReply() async {
        let body = LiveBody()
        let conversation = anthropicConversation(FakeTransport([.live(body)]))

        let task = conversation.summarize()
        body.send(Self.firstPart)
        await eventually { conversation.messages[1].text == "第一部分" }
        conversation.stop()

        #expect(conversation.messages[1].status == .stopped)
        #expect(!conversation.isStreaming)
        #expect(conversation.canAsk)
        await task?.value
        await eventually { body.wasTerminated }
        #expect(conversation.messages[1].text == "第一部分")
        #expect(conversation.messages[1].status == .stopped)
    }

    @Test("取消调用方的任务：流和底层请求一起结束，回复标为已停止而不是出错")
    func cancellingTheTaskStopsTheReply() async {
        let body = LiveBody()
        let conversation = openAIConversation(FakeTransport([.live(body)]))

        let task = conversation.ask("讲个长故事")
        body.send("data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"从前\"},\"finish_reason\":null}]}\n\n")
        await eventually { conversation.messages[1].text == "从前" }
        task?.cancel()
        await task?.value

        #expect(conversation.messages[1].text == "从前")
        #expect(conversation.messages[1].status == .stopped)
        #expect(body.wasTerminated)
    }

    @Test("停止后的部分回复随追问一起发送；什么都没收到就停止的那一轮不发")
    func stoppedRepliesAreInTheHistoryOnlyIfNotEmpty() async throws {
        let first = LiveBody()
        let second = LiveBody()
        let transport = FakeTransport([.live(first), .live(second), .sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        let task = conversation.summarize()
        first.send(Self.firstPart)
        await eventually { conversation.messages[1].text == "第一部分" }
        conversation.stop()
        await task?.value

        let empty = conversation.ask("换个说法")
        await eventually { transport.requests.count == 2 }
        conversation.stop()
        await empty?.value

        await conversation.ask("继续")?.value

        let messages = try #require(transport.bodies[2]["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["user", "assistant", "user"])
        #expect(messages[1]["content"] == "第一部分")
        #expect(messages[2]["content"] == "继续")
    }
}
