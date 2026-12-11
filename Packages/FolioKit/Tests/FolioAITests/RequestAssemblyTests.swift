import Foundation
import Testing
import FolioAI

extension FakeTransport {
    /// The system prompt and messages of the `index`th request (Anthropic shape).
    func sent(_ index: Int) -> (system: String, messages: [[String: String]]) {
        let body = bodies[index]
        return (body["system"] as? String ?? "", body["messages"] as? [[String: String]] ?? [])
    }
}

@Suite("拼装请求：Note 的文本、选区标记、回复语言、快照")
@MainActor
struct RequestAssemblyTests {
    @Test("system prompt 带 Title、Notebook 名和正文，并约定回复语言")
    func theSystemPromptCarriesTheNoteAndTheLanguageRules() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value

        let system = transport.sent(0).system
        #expect(system.contains("Title: 周报\nNotebook: 工作\n\n本周完成了 FolioAI 的设计。\n下周开始实现。"))
        #expect(system.contains("When the user writes their own question, reply in the language of that question."))
        #expect(system.contains("For the app's fixed requests (summarize the note, explain the selected text), reply in the main language of the note body."))
        #expect(!system.contains("<<<SELECTION>>>"))
    }

    @Test("Inbox 里的 Note 没有 Notebook 行")
    func anInboxNoteHasNoNotebookLine() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport, note: NoteContext(title: "随手记", notebook: nil, body: "买牛奶"))

        await conversation.summarize()?.value

        #expect(transport.sent(0).system.contains("Title: 随手记\n\n买牛奶"))
        #expect(!transport.sent(0).system.contains("Notebook:"))
    }

    @Test("总结：第一条消息是固定的总结指令，要求用正文的主要语言回答")
    func summarizeSendsTheFixedInstruction() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value

        #expect(transport.sent(0).messages == [["role": "user", "content": "Summarize this note. Reply in the main language of the note body."]])
        #expect(conversation.messages[0].kind == .summarize)
    }

    @Test("解释选中文字：正文里用标记标出选区，第一条消息引用选中的文字")
    func explainingMarksTheSelectionInTheBody() async throws {
        let transport = FakeTransport([.sse(Recording.anthropic(["意思是……"]))])
        let conversation = anthropicConversation(transport)
        conversation.selection = (weeklyReport.body as NSString).range(of: "FolioAI")

        await conversation.explainSelection()?.value

        let (system, messages) = transport.sent(0)
        #expect(system.contains("本周完成了 <<<SELECTION>>>FolioAI<<<END SELECTION>>> 的设计。\n下周开始实现。"))
        #expect(system.contains("the text the user selected is wrapped in <<<SELECTION>>> and <<<END SELECTION>>>"))
        let first = try #require(messages.first?["content"])
        #expect(first.hasPrefix("Explain the selected text in the context of the note. Reply in the main language of the note body."))
        #expect(first.hasSuffix("<<<SELECTION>>>FolioAI<<<END SELECTION>>>"))
        #expect(conversation.messages[0].kind == .explainSelection("FolioAI"))
    }

    @Test("选区按 UTF-16 计（和文本视图一致），emoji 前后也标得对")
    func selectionRangesAreUTF16() async {
        let body = "👍🏻 很好的 idea"
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport, note: NoteContext(title: "t", notebook: nil, body: body))
        conversation.selection = (body as NSString).range(of: "idea")

        await conversation.explainSelection()?.value

        #expect(transport.sent(0).system.contains("👍🏻 很好的 <<<SELECTION>>>idea<<<END SELECTION>>>"))
    }

    @Test("自由提问：第一条消息就是用户的问题")
    func askingSendsTheQuestionAsIs() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.ask("  What's planned for next week?\n")?.value

        #expect(transport.sent(0).messages == [["role": "user", "content": "What's planned for next week?"]])
        #expect(conversation.messages[0].text == "What's planned for next week?")
    }

    @Test("追问：完整历史随请求发送，system prompt 不变")
    func followUpsSendTheWholeHistory() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["要点一。"])), .sse(Recording.anthropic(["展开说……"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        await conversation.ask("展开第一点")?.value

        #expect(transport.sent(1).system == transport.sent(0).system)
        #expect(transport.sent(1).messages == [
            ["role": "user", "content": "Summarize this note. Reply in the main language of the note body."],
            ["role": "assistant", "content": "要点一。"],
            ["role": "user", "content": "展开第一点"],
        ])
        #expect(conversation.messages.map(\.role) == [.user, .assistant, .user, .assistant])
    }

    @Test("快照：首轮之后改了正文，后续请求仍用首轮的正文，并报告正文已修改")
    func theFirstSnapshotIsKept() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"])), .sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)
        #expect(!conversation.isNoteChangedSinceSnapshot)

        await conversation.summarize()?.value
        #expect(!conversation.isNoteChangedSinceSnapshot)
        conversation.note.body = "全部重写了。"
        #expect(conversation.isNoteChangedSinceSnapshot)
        await conversation.ask("还有呢？")?.value

        #expect(transport.sent(1).system == transport.sent(0).system)
        #expect(!transport.sent(1).system.contains("全部重写了。"))
    }

    @Test("快照：还没有一轮成功时改了正文，不报告正文已修改，下一条消息用最新的正文")
    func noChangeIsReportedBeforeTheSnapshotIsFixed() async {
        let transport = FakeTransport([.failure(URLError(.notConnectedToInternet)), .sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        conversation.note.body = "全部重写了。"
        #expect(!conversation.isNoteChangedSinceSnapshot)

        await conversation.retry()?.value
        #expect(transport.sent(1).system.contains("全部重写了。"))
        #expect(!conversation.isNoteChangedSinceSnapshot)
    }

    @Test("清空：对话和快照都丢掉，下一条消息用最新的正文")
    func clearingStartsOverWithTheCurrentBody() async {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"])), .sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        conversation.note.body = "全部重写了。"
        conversation.clear()

        #expect(conversation.messages.isEmpty)
        #expect(!conversation.isNoteChangedSinceSnapshot)
        await conversation.summarize()?.value
        #expect(transport.sent(1).system.contains("全部重写了。"))
        #expect(transport.sent(1).messages.count == 1)
    }

    @Test("清空会停掉进行中的回复")
    func clearingStopsAReplyInProgress() async {
        let body = LiveBody()
        let conversation = anthropicConversation(FakeTransport([.live(body)]))

        let task = conversation.summarize()
        body.send(Recording.anthropic(["写到"]).components(separatedBy: "event: content_block_stop")[0])
        await eventually { conversation.messages.last?.text == "写到" }
        conversation.clear()
        await task?.value

        #expect(conversation.messages.isEmpty)
        #expect(!conversation.isStreaming)
        #expect(body.wasTerminated)
    }

    @Test("对话中途解释选中文字：不再改动快照，选中的文字放在消息里")
    func explainingMidConversationQuotesTheSelection() async throws {
        let transport = FakeTransport([.sse(Recording.anthropic(["好"])), .sse(Recording.anthropic(["好"]))])
        let conversation = anthropicConversation(transport)

        await conversation.summarize()?.value
        conversation.selection = (weeklyReport.body as NSString).range(of: "下周开始实现")
        await conversation.explainSelection()?.value

        #expect(transport.sent(1).system == transport.sent(0).system)
        let last = try #require(transport.sent(1).messages.last?["content"])
        #expect(last.hasSuffix("<<<SELECTION>>>下周开始实现<<<END SELECTION>>>"))
    }

    @Test("切换 Provider 和模型：从下一条消息起生效，完整历史发给新 Provider")
    func switchingProviderSendsTheHistoryToTheNewOne() async throws {
        let anthropic = FakeTransport([.sse(Recording.anthropic(["Claude 的总结"]))])
        let deepseek = FakeTransport([.sse(Recording.openAI(["DeepSeek 的补充"]))])
        let conversation = anthropicConversation(anthropic)

        await conversation.summarize()?.value
        conversation.provider = OpenAICompatibleProvider(baseURL: URL(string: "https://api.deepseek.com/v1")!,
                                                         apiKey: "sk-test", transport: deepseek)
        conversation.model = "deepseek-chat"
        await conversation.ask("还漏了什么？")?.value

        #expect(anthropic.requests.count == 1)
        #expect(deepseek.requests.count == 1)
        let body = deepseek.bodies[0]
        #expect(body["model"] as? String == "deepseek-chat")
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user", "assistant", "user"])
        #expect(messages[0]["content"] == anthropic.sent(0).system)
        #expect(messages[2]["content"] == "Claude 的总结")
        #expect(messages[3]["content"] == "还漏了什么？")
        #expect(conversation.messages.map(\.text).suffix(1) == ["DeepSeek 的补充"])
    }

    @Test("状态变化时通知调用方")
    func changesAreReported() async {
        let conversation = anthropicConversation(FakeTransport([.sse(Recording.anthropic(["一", "二"]))]))
        var changes = 0
        conversation.onChange = { changes += 1 }

        await conversation.summarize()?.value

        #expect(changes >= 4) // the question, the empty reply, two deltas, done
    }
}
