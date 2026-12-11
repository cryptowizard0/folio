import Foundation
import Testing
import FolioAI

let weeklyReport = NoteText(title: "周报", notebook: "工作", body: "本周完成了 FolioAI 的设计。\n下周开始实现。")

@MainActor
func anthropicConversation(_ transport: FakeTransport, note: NoteText = weeklyReport) -> Conversation {
    Conversation(note: note, provider: AnthropicProvider(apiKey: "sk-ant-test", transport: transport),
                 model: "claude-sonnet-4-5")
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
}
