import Foundation
import Observation
import FolioAI

/// The model providers the user has set up and the global default (docs/dev/ai.md §3.2, §3.6), for SwiftUI: an observable
/// mirror of FolioAI's `ProviderSettings`, which does the storing (entries in UserDefaults, API keys in
/// `Application Support/Folio/AI Keys`, never in the Vault). One instance, shared by Settings and the AI sidebar, and so
/// is the in-memory cache of each provider's model list (`ModelCatalog`).
@MainActor @Observable
final class AIConfiguration {
    /// Edit through this; `providers` and `defaultChoice` follow.
    @ObservationIgnored let settings: ProviderSettings
    private(set) var providers: [ProviderConfig]
    /// What a new conversation uses; `nil` when no provider is set up.
    private(set) var defaultChoice: ModelChoice?
    /// Bumped on every change, including an API key saved for an entry that otherwise stayed the same.
    private(set) var revision = 0
    /// The fetched model lists; read them through `modelList(for:)` so views follow their changes.
    @ObservationIgnored let modelCatalog: ModelCatalog
    private var modelListRevision = 0

    init(settings: ProviderSettings = ProviderSettings(keys: FileAPIKeyStore(directory: FileAPIKeyStore.defaultDirectory))) {
        self.settings = settings
        modelCatalog = ModelCatalog(settings: settings)
        providers = settings.providers
        defaultChoice = settings.defaultChoice
        settings.onChange = { [weak self] in
            guard let self else { return }
            providers = settings.providers
            defaultChoice = settings.defaultChoice
            revision += 1
            modelCatalog.settingsChanged()
        }
        modelCatalog.onChange = { [weak self] in self?.modelListRevision += 1 }
    }

    /// The provider's fetched model list and whether it's loading or failed; `nil` before it was first asked for.
    func modelList(for providerID: UUID) -> ModelCatalog.Entry? {
        _ = modelListRevision
        return modelCatalog.entry(for: providerID)
    }

    /// Fetches the provider's model list unless it's cached or on its way; `force` (「刷新」, 「重试」) fetches anyway.
    /// Only the entry's credentials are sent.
    func loadModels(for providerID: UUID, force: Bool = false) {
        modelCatalog.load(providerID, force: force)
    }

    /// The models to offer for a provider: the ones always wanted first (its default, the one chosen now), then the
    /// fetched list, without blanks or repeats.
    func models(for providerID: UUID, including wanted: [String]) -> [String] {
        var seen = Set<String>()
        return (wanted + (modelList(for: providerID)?.models ?? []))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
