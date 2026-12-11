import Foundation
import Observation
import FolioAI

/// The model providers the user has set up and the global default (docs/ai.md §3.2, §3.6), for SwiftUI: an observable
/// mirror of FolioAI's `ProviderSettings`, which does the storing (entries in UserDefaults, API keys in
/// `Application Support/Folio/AI Keys`, never in the Vault). One instance, shared by Settings and the AI sidebar.
@MainActor @Observable
final class AIConfiguration {
    /// Edit through this; `providers` and `defaultChoice` follow.
    @ObservationIgnored let settings: ProviderSettings
    private(set) var providers: [ProviderConfig]
    /// What a new conversation uses; `nil` when no provider is set up.
    private(set) var defaultChoice: ModelChoice?
    /// Bumped on every change, including an API key saved for an entry that otherwise stayed the same.
    private(set) var revision = 0

    init(settings: ProviderSettings = ProviderSettings(keys: FileAPIKeyStore(directory: FileAPIKeyStore.defaultDirectory))) {
        self.settings = settings
        providers = settings.providers
        defaultChoice = settings.defaultChoice
        settings.onChange = { [weak self] in
            guard let self else { return }
            providers = settings.providers
            defaultChoice = settings.defaultChoice
            revision += 1
        }
    }
}

extension ProviderConfig.Kind {
    var title: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAICompatible: "OpenAI 兼容"
        }
    }

    /// What the base URL field shows when it's empty.
    var baseURLPrompt: String {
        switch self {
        case .anthropic: "https://api.anthropic.com"
        case .openAICompatible: "https://api.openai.com/v1"
        }
    }
}
