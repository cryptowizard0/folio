import Foundation
import Testing
import FolioAI

let weeklyReport = NoteContext(title: "周报", notebook: "工作", body: "本周完成了 FolioAI 的设计。\n下周开始实现。")

@MainActor
func anthropicConversation(_ transport: FakeTransport, note: NoteContext = weeklyReport) -> Conversation {
    Conversation(note: note, provider: AnthropicProvider(apiKey: "sk-ant-test", transport: transport),
                 model: "claude-sonnet-4-5")
}

@MainActor
func openAIConversation(_ transport: FakeTransport, note: NoteContext = weeklyReport) -> Conversation {
    Conversation(note: note,
                 provider: OpenAICompatibleProvider(baseURL: URL(string: "https://api.deepseek.com/v1")!,
                                                    apiKey: "sk-test", transport: transport),
                 model: "deepseek-chat")
}

@Suite("流式回复：文本增量按顺序拼接，结束原因被记下")
@MainActor
struct StreamingTests {
    @Test("Anthropic：总结的回复逐段拼成一条完成的 assistant 消息")
    func anthropicTextDeltasAreJoinedInOrder() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["这篇笔记", "讲的是", "周报。"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value

        #expect(conversation.messages.count == 2)
        #expect(conversation.messages[0].role == .user)
        #expect(conversation.messages[0].kind == .summarize)
        #expect(conversation.messages[1].role == .assistant)
        #expect(conversation.messages[1].text == "这篇笔记讲的是周报。")
        #expect(conversation.messages[1].status == .finished(.completed))
        #expect(conversation.messages[1].usage == Usage(inputTokens: 120, outputTokens: 15))
        #expect(!conversation.isStreaming)
    }

    @Test("OpenAI 兼容：回复逐段拼接，行和 UTF-8 字符被拆在不同的块里也一样")
    func openAITextDeltasAreJoinedInOrder() async {
        let transport = FakeTransport([.sse(Recording.openAI(["Hello", "，世界", "！"]), chunkSize: 3)])
        let conversation = openAIConversation(transport)

        await conversation.ask("打个招呼")?.value

        #expect(conversation.messages.map(\.text) == ["打个招呼", "Hello，世界！"])
        #expect(conversation.messages[0].kind == .question)
        #expect(conversation.messages[1].status == .finished(.completed))
    }

    @Test("OpenAI 兼容：网关主动附带的用量被记下")
    func openAIUsageIsRecordedWhenSent() async {
        let transport = FakeTransport([.sse(Recording.openAI(["好"], usage: (prompt: 80, completion: 2)))])
        let conversation = openAIConversation(transport)

        await conversation.ask("你好")?.value

        #expect(conversation.messages[1].usage == Usage(inputTokens: 80, outputTokens: 2))
    }

    @Test("Anthropic 的 thinking block 被忽略：不报错，也不混进正文")
    func anthropicThinkingIsIgnored() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["要点：", "设计完成。"], thinking: true))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value

        #expect(conversation.messages[1].text == "要点：设计完成。")
        #expect(conversation.messages[1].status == .finished(.completed))
    }

    @Test("OpenAI 兼容端的 reasoning_content 被忽略：不报错，也不混进正文")
    func openAIReasoningContentIsIgnored() async {
        let transport = FakeTransport([.sse(Recording.openAI(["意思是……"], reasoning: true))])
        let conversation = openAIConversation(transport)

        await conversation.ask("这句话什么意思")?.value

        #expect(conversation.messages[1].text == "意思是……")
        #expect(conversation.messages[1].status == .finished(.completed))
    }

    @Test("三种结束原因：正常结束、达到输出上限、被拒绝", arguments: [
        ("end_turn", "stop", StopReason.completed),
        ("max_tokens", "length", StopReason.maxTokens),
        ("refusal", "content_filter", StopReason.refused),
    ])
    func stopReasonsAreRecorded(anthropicReason: String, openAIReason: String, expected: StopReason) async {
        let anthropic = anthropicConversation(FakeTransport([.sse(Recording.anthropic(["x"], stopReason: anthropicReason))]))
        let openAI = openAIConversation(FakeTransport([.sse(Recording.openAI(["x"], finishReason: openAIReason))]))

        await anthropic.ask("问")?.value
        await openAI.ask("问")?.value

        #expect(anthropic.messages[1].status == .finished(expected))
        #expect(openAI.messages[1].status == .finished(expected))
    }

    @Test("CRLF 换行的 SSE 也能解析")
    func crlfLineEndingsAreAccepted() async {
        let body = Recording.openAI(["一", "二"]).replacingOccurrences(of: "\n", with: "\r\n")
        let conversation = openAIConversation(FakeTransport([.sse(body)]))

        await conversation.ask("数数")?.value

        #expect(conversation.messages[1].text == "一二")
        #expect(conversation.messages[1].status == .finished(.completed))
    }
}
