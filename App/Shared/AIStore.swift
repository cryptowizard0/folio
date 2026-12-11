import Foundation
import Observation
import FolioAI
import FolioCore

/// The AI sidebar's state (docs/dev/ai.md §3.3, §3.5). FolioAI's `Conversation` holds the logic: what can be sent, the
/// snapshot, stopping, retrying, switching models, the overlong fallback. This is only the glue to the app: it feeds
/// the conversation the open Note (the title draft, the Notebook's name, the in-memory body with unsaved edits and no
/// front matter), the editor's selection, the download state, the view mode and the chosen provider; mirrors its state
/// for SwiftUI; and ties it to the Note's lifecycle:
/// - switching or closing the Note (which also happens on going to the Bookshelf or the Trash): stop and clear;
/// - closing the sidebar: stop only, the conversation stays;
/// - 「清空」: stop and clear.
@MainActor @Observable
final class AIStore {
    /// Whether the sidebar is shown. Hiding it stops the reply but keeps the conversation.
    var isPresented = false {
        didSet { if !isPresented { conversation?.stop() } }
    }

    // MARK: The conversation's state, mirrored

    private(set) var messages: [ConversationMessage] = []
    private(set) var isStreaming = false
    private(set) var canSummarize = false
    private(set) var canExplainSelection = false
    private(set) var canAsk = false
    private(set) var canRetry = false
    private(set) var usedSelectionOnlyFallback = false
    private(set) var isNoteChangedSinceSnapshot = false

    // MARK: Provider and model

    /// What the user picked in the sidebar for this Note; `nil` follows the global default.
    private var pickedChoice: ModelChoice?
    /// Why the chosen provider can't be used (a missing API key…), in words for the user; `nil` when it can.
    private(set) var providerProblem: String?

    @ObservationIgnored private let store: AppStore
    @ObservationIgnored let configuration: AIConfiguration
    @ObservationIgnored private var conversation: Conversation?
    /// The editor's last reported selection; only passed on while the view mode shows the editor.
    @ObservationIgnored private var editorSelection: NSRange?
    @ObservationIgnored private var session: Int?
    @ObservationIgnored private var loadToken: Int?
    @ObservationIgnored private var viewMode: ViewMode?
    /// The choice and settings revision the conversation's provider was made for.
    @ObservationIgnored private var providerMadeFor: (choice: ModelChoice, revision: Int)?

    init(store: AppStore, configuration: AIConfiguration) {
        self.store = store
        self.configuration = configuration
        track()
    }

    /// The sidebar and its menu command are only available with a Note open (not on the Bookshelf or in the Trash).
    var isAvailable: Bool {
        store.phase == .ready && store.openNote != nil && !store.sidebarSelection.showsBooks
            && store.sidebarSelection != .trash
    }

    /// No provider is set up: the sidebar points to Settings.
    var needsSetup: Bool { configuration.providers.isEmpty }

    /// What the next message is sent to: the pick, while its provider exists, else the global default.
    var choice: ModelChoice? {
        if let pickedChoice, configuration.providers.contains(where: { $0.id == pickedChoice.providerID }) {
            return pickedChoice
        }
        return configuration.defaultChoice
    }

    func toggle() {
        isPresented = !isPresented && isAvailable
    }

    /// Takes effect from the next message; the conversation so far goes along.
    func choose(_ choice: ModelChoice) {
        pickedChoice = choice
    }

    // MARK: Actions

    func summarize() {
        guard prepareProvider() else { return }
        conversation?.summarize()
    }

    func explainSelection() {
        guard prepareProvider() else { return }
        conversation?.explainSelection()
    }

    /// Returns whether the question was sent (the input field is cleared then).
    func ask(_ question: String) -> Bool {
        guard prepareProvider() else { return false }
        return conversation?.ask(question) != nil
    }

    func retry() {
        guard prepareProvider() else { return }
        conversation?.retry()
    }

    func stop() {
        conversation?.stop()
    }

    func clear() {
        conversation?.clear()
    }

    /// The editor's selection changed (Edit and Split modes).
    func editorSelectionChanged(_ range: NSRange) {
        editorSelection = range
        guard let conversation else { return }
        conversation.selection = range
        mirror(conversation)
    }

    /// The Markdown of a reply, for 「复制」.
    func text(ofMessage id: Int) -> String? {
        messages.first { $0.id == id }?.text
    }

    // MARK: Keeping up with the app

    /// Runs `sync()` now and again after anything it read changes.
    private func track() {
        withObservationTracking {
            sync()
        } onChange: { [weak self] in
            // Called before the change is made: look again once it has been.
            Task { @MainActor in self?.track() }
        }
    }

    private func sync() {
        if store.noteSession != session {
            session = store.noteSession
            conversation?.clear()
            editorSelection = nil
            pickedChoice = nil
        }
        if store.bodyLoadToken != loadToken || store.viewMode != viewMode {
            // The editor was reloaded or replaced, and its selection with it.
            loadToken = store.bodyLoadToken
            viewMode = store.viewMode
            editorSelection = nil
        }
        if !isAvailable, isPresented { isPresented = false }

        let note = NoteContext(title: store.titleDraft, notebook: store.openNote?.notebook, body: store.body)
        if conversation == nil, store.openNote != nil, let provider = makeProvider() {
            let conversation = Conversation(note: note, provider: provider.provider, model: provider.model)
            conversation.onChange = { [weak self, weak conversation] in
                guard let self, let conversation else { return }
                mirror(conversation)
            }
            self.conversation = conversation
        } else {
            _ = prepareProvider(onlyIfChanged: true)
        }
        guard let conversation else { return }
        conversation.note = note
        conversation.isDownloading = store.openNoteIsDownloading
        conversation.showsEditor = store.viewMode.showsEditor
        conversation.selection = editorSelection
        mirror(conversation)
    }

    /// Points the conversation at the chosen provider, made afresh so a key just saved in Settings is used.
    /// Returns whether there is a usable one.
    private func prepareProvider(onlyIfChanged: Bool = false) -> Bool {
        guard let conversation else { return false }
        if onlyIfChanged, let choice, let made = providerMadeFor, made.choice == choice,
           made.revision == configuration.revision {
            return providerProblem == nil
        }
        guard let made = makeProvider() else { return false }
        conversation.provider = made.provider
        conversation.model = made.model
        return true
    }

    private func makeProvider() -> (provider: any LLMProvider, model: String)? {
        guard let choice else {
            providerMadeFor = nil
            providerProblem = nil
            return nil
        }
        providerMadeFor = (choice, configuration.revision)
        do {
            let provider = try configuration.settings.makeProvider(choice.providerID)
            let model = choice.model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !model.isEmpty else { throw ProviderConfigError.missingModel }
            providerProblem = nil
            return (provider, model)
        } catch {
            providerProblem = userMessage(for: error)
            return nil
        }
    }

    private func mirror(_ conversation: Conversation) {
        messages = conversation.messages
        isStreaming = conversation.isStreaming
        canSummarize = conversation.canSummarize
        canExplainSelection = conversation.canExplainSelection
        canAsk = conversation.canAsk
        canRetry = conversation.canRetry
        usedSelectionOnlyFallback = conversation.usedSelectionOnlyFallback
        isNoteChangedSinceSnapshot = conversation.isNoteChangedSinceSnapshot
    }
}
