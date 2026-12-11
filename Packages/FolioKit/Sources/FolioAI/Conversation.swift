import Foundation

/// The note the AI sidebar is about, as plain text: FolioAI doesn't read the Vault, the app hands it what it shows.
public struct NoteContext: Sendable, Equatable {
    public var title: String
    /// `nil` for a note in the Inbox.
    public var notebook: String?
    /// The body without front matter, including unsaved edits.
    public var body: String

    public init(title: String, notebook: String?, body: String) {
        self.title = title
        self.notebook = notebook
        self.body = body
    }
}

public struct ConversationMessage: Identifiable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The fixed "summarize this note" request.
        case summarize
        /// The fixed "explain the selected text" request, with the text that was selected.
        case explainSelection(String)
        /// A question the user typed (the first one, or a follow-up).
        case question
        /// The model's answer.
        case reply
    }

    public enum Status: Sendable, Equatable {
        case streaming
        case finished(StopReason)
        /// The user stopped it; `text` holds what had arrived.
        case stopped
        case failed(ConversationError)
    }

    public let id: Int
    public let role: ChatMessage.Role
    public let kind: Kind
    /// For user messages, what was sent to the model; for replies, the Markdown received so far.
    public internal(set) var text: String
    /// `nil` for user messages.
    public internal(set) var status: Status?
    public internal(set) var usage: Usage?
}

public enum ConversationError: Error, Sendable, Equatable {
    /// The note alone doesn't fit in the model's context window.
    case noteTooLong
    /// The conversation has grown past the model's context window; clearing it starts over.
    case conversationTooLong
    case provider(LLMError)
}

/// The AI sidebar's conversation about one note (docs/dev/ai.md §3.3–3.5): everything about it that can be tested
/// without the app. The app's `AIStore` feeds it the note's text, the selection and the chosen provider, and shows
/// its state; it calls `onChange` whenever that state changes.
@MainActor
public final class Conversation {
    // MARK: Inputs, kept current by the app

    /// The note as it is now. The conversation keeps sending the snapshot taken at its first message.
    public var note: NoteContext
    /// The selected range of `note.body` (UTF-16, as text views report it). `nil` when nothing is selected.
    public var selection: NSRange?
    /// The view mode shows the editor (Edit, Split). In Preview the body is rendered in a web view, whose selection
    /// isn't read, so there is nothing to explain.
    public var showsEditor = true
    /// The note is still downloading from iCloud: its body is a placeholder.
    public var isDownloading = false
    /// Switching provider or model takes effect from the next message; the history goes along.
    public var provider: any LLMProvider
    public var model: String
    /// The maximum output per reply; `nil` leaves it to the provider.
    public var maxTokens: Int?
    public var onChange: (@MainActor () -> Void)?

    // MARK: State

    public private(set) var messages: [ConversationMessage] = [] {
        didSet { onChange?() }
    }

    /// The note was too long for "explain the selected text", so only the title and the selection were sent.
    public private(set) var usedSelectionOnlyFallback = false {
        didSet { onChange?() }
    }

    public var isStreaming: Bool { messages.last?.status == .streaming }

    /// The note's body has changed since the snapshot the conversation is using. Only once the snapshot is fixed: until
    /// an exchange has gone through, the next message takes a fresh one anyway.
    public var isNoteChangedSinceSnapshot: Bool {
        guard let snapshot, !history.isEmpty else { return false }
        return snapshot.note.body != note.body
    }

    public var canAsk: Bool { !isDownloading && !isStreaming }
    public var canSummarize: Bool { canAsk && !note.body.allSatisfy(\.isWhitespace) }
    public var canExplainSelection: Bool { canSummarize && selectedText != nil }
    /// The last reply failed, so its question can be sent again.
    public var canRetry: Bool {
        guard canAsk, messages.count >= 2, case .failed? = messages.last?.status else { return false }
        return true
    }

    private struct Snapshot {
        var note: NoteContext
        var system: String
    }

    private var snapshot: Snapshot?
    private var task: Task<Void, Never>?
    /// Bumped by `stop()`/`clear()` and every new request, so an outdated request can't touch the state.
    private var generation = 0
    private var nextID = 0

    public init(note: NoteContext, provider: any LLMProvider, model: String) {
        self.note = note
        self.provider = provider
        self.model = model
    }

    // MARK: Actions

    /// Returns the request's task (tests await it), or `nil` when the action isn't available.
    @discardableResult
    public func summarize() -> Task<Void, Never>? {
        guard canSummarize else { return nil }
        return send(.summarize, text: Prompt.summarize, marking: nil)
    }

    @discardableResult
    public func explainSelection() -> Task<Void, Never>? {
        guard canExplainSelection, let selectedText else { return nil }
        return send(.explainSelection(selectedText), text: Prompt.explain(selectedText), marking: selection)
    }

    /// The first question, or a follow-up.
    @discardableResult
    public func ask(_ question: String) -> Task<Void, Never>? {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAsk, !question.isEmpty else { return nil }
        return send(.question, text: question, marking: nil)
    }

    /// Sends the question of a failed reply again.
    @discardableResult
    public func retry() -> Task<Void, Never>? {
        guard canRetry else { return nil }
        let question = messages[messages.count - 2]
        messages.removeLast(2)
        var marking: NSRange?
        if case let .explainSelection(selected) = question.kind, selectedText == selected { marking = selection }
        return send(question.kind, text: question.text, marking: marking)
    }

    /// Stops the reply being streamed, keeping what has arrived.
    public func stop() {
        guard isStreaming else { return }
        generation += 1
        task?.cancel()
        task = nil
        messages[messages.count - 1].status = .stopped
    }

    /// Stops any reply and forgets the conversation; the next message takes a fresh snapshot.
    public func clear() {
        generation += 1
        task?.cancel()
        task = nil
        messages = []
        snapshot = nil
        usedSelectionOnlyFallback = false
    }

    // MARK: Sending

    private var selectedText: String? {
        guard showsEditor, let selection, let range = Range(selection, in: note.body) else { return nil }
        let text = String(note.body[range])
        return text.allSatisfy(\.isWhitespace) ? nil : text
    }

    /// The exchanges the model has seen: replies that failed or came back empty are left out, with their question.
    private var history: [ChatMessage] {
        var history: [ChatMessage] = []
        var index = 0
        while index + 1 < messages.count {
            let (question, reply) = (messages[index], messages[index + 1])
            switch reply.status {
            case .finished?, .stopped?:
                if !reply.text.isEmpty { history += [.user(question.text), .assistant(reply.text)] }
            default:
                break
            }
            index += 2
        }
        return history
    }

    /// - Parameter marking: The selection to mark in the note if this message starts the conversation.
    private func send(_ kind: ConversationMessage.Kind, text: String, marking: NSRange?) -> Task<Void, Never> {
        let history = history
        let isFirstTurn = history.isEmpty
        if isFirstTurn {
            snapshot = Snapshot(note: note, system: Prompt.system(for: note, marking: marking))
            usedSelectionOnlyFallback = false
        }
        append(.user, kind, text: text)
        append(.assistant, .reply, text: "", status: .streaming)

        generation += 1
        let request = ChatRequest(model: model, system: snapshot!.system, messages: history + [.user(text)],
                                  maxTokens: maxTokens)
        let (provider, generation) = (provider, generation)
        let task = Task { await run(request, provider: provider, generation: generation, kind: kind,
                                    isFirstTurn: isFirstTurn) }
        self.task = task
        return task
    }

    private func run(_ request: ChatRequest, provider: any LLMProvider, generation: Int,
                     kind: ConversationMessage.Kind, isFirstTurn: Bool) async {
        var request = request
        while true {
            do {
                for try await event in provider.stream(request) {
                    guard generation == self.generation else { return }
                    switch event {
                    case let .textDelta(text):
                        messages[messages.count - 1].text += text
                    case let .done(reason, usage):
                        messages[messages.count - 1].usage = usage
                        finish(.finished(reason))
                        return
                    }
                }
                guard generation == self.generation else { return }
                finish(Task.isCancelled ? .stopped : .failed(.provider(.invalidResponse("the reply ended early"))))
                return
            } catch {
                guard generation == self.generation else { return }
                switch error {
                case is CancellationError:
                    finish(.stopped)
                case LLMError.contextTooLong where isFirstTurn:
                    // A fixed fallback, not the model's choice (ADR-0003): explain with the title and selection only.
                    if case let .explainSelection(selected) = kind, !usedSelectionOnlyFallback, let snapshot {
                        usedSelectionOnlyFallback = true
                        let system = Prompt.system(forSelection: selected, of: snapshot.note.title,
                                                   in: snapshot.note.notebook)
                        self.snapshot?.system = system
                        request.system = system
                        messages[messages.count - 1].text = ""
                        continue
                    }
                    finish(.failed(.noteTooLong))
                case LLMError.contextTooLong:
                    finish(.failed(.conversationTooLong))
                case let error as LLMError:
                    finish(.failed(.provider(error)))
                default:
                    finish(.failed(.provider(.invalidResponse(String(describing: error)))))
                }
                return
            }
        }
    }

    private func finish(_ status: ConversationMessage.Status) {
        messages[messages.count - 1].status = status
        task = nil
    }

    private func append(_ role: ChatMessage.Role, _ kind: ConversationMessage.Kind, text: String,
                        status: ConversationMessage.Status? = nil) {
        messages.append(ConversationMessage(id: nextID, role: role, kind: kind, text: text, status: status))
        nextID += 1
    }
}
