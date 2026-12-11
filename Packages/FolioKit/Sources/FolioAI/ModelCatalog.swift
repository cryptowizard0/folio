import Foundation

/// The models each saved provider entry offers, fetched from the service (`ModelList`) and kept in memory only, for
/// Settings and the AI sidebar to share. Keyed by the entry's `id`; a list is dropped when its entry's kind, base URL
/// or API key changes. An entry saved without a default model gets the first model of its first list.
@MainActor
public final class ModelCatalog {
    public struct Entry: Sendable, Equatable {
        /// The last list fetched; `nil` until one arrives.
        public var models: [String]?
        public var isLoading: Bool
        /// What to tell the user about the last fetch, when it failed.
        public var errorMessage: String?

        public init(models: [String]?, isLoading: Bool, errorMessage: String?) {
            self.models = models
            self.isLoading = isLoading
            self.errorMessage = errorMessage
        }
    }

    public let settings: ProviderSettings
    /// Called whenever an entry changes.
    public var onChange: (@MainActor () -> Void)?

    private let transport: any HTTPTransport
    private var entries: [UUID: Entry] = [:]
    /// What each entry's list was fetched with, and the fetch on its way.
    private var fetches: [UUID: Fetch] = [:]

    /// Everything a list depends on. A change to any of it makes the list stale.
    private struct Credentials: Equatable {
        var kind: ProviderConfig.Kind
        var baseURL: String
        var apiKey: String
    }

    private struct Fetch {
        var credentials: Credentials
        var task: Task<Void, Never>?
        var token = UUID()
    }

    public init(settings: ProviderSettings, transport: any HTTPTransport = URLSessionTransport()) {
        self.settings = settings
        self.transport = transport
    }

    public func entry(for providerID: UUID) -> Entry? {
        entries[providerID]
    }

    /// Starts fetching the entry's list unless it's already there or on its way; `force` fetches it again anyway.
    /// Returns the fetch, or `nil` when none was started.
    @discardableResult
    public func load(_ providerID: UUID, force: Bool = false) -> Task<Void, Never>? {
        if let entry = entries[providerID], entry.isLoading || (!force && entry.models != nil) { return nil }
        guard let config = settings.provider(providerID) else { return nil }
        let apiKey = (try? settings.apiKey(for: providerID)) ?? nil
        var fetch = Fetch(credentials: credentials(config, apiKey: apiKey))
        let token = fetch.token
        let transport = transport
        update(providerID) { $0.isLoading = true }
        let task = Task {
            let result: Result<[String], Error>
            do {
                result = .success(try await ModelList.fetch(config, apiKey: apiKey, transport: transport))
            } catch {
                result = .failure(error)
            }
            finish(providerID, token: token, result)
        }
        fetch.task = task
        fetches[providerID] = fetch
        return task
    }

    /// Drops the lists of removed entries and of those whose kind, base URL or API key changed (cancelling their
    /// fetches). Call on every settings change.
    public func settingsChanged() {
        for id in Set(entries.keys).union(fetches.keys) {
            let current = settings.provider(id).map { credentials($0, apiKey: (try? settings.apiKey(for: id)) ?? nil) }
            guard current == nil || current != fetches[id]?.credentials else { continue }
            fetches.removeValue(forKey: id)?.task?.cancel()
            entries.removeValue(forKey: id)
            onChange?()
        }
    }

    private func finish(_ providerID: UUID, token: UUID, _ result: Result<[String], Error>) {
        // A fetch made stale by a settings change, or replaced, says nothing about the entry as it is now.
        guard fetches[providerID]?.token == token else { return }
        fetches[providerID]?.task = nil
        switch result {
        case let .success(models):
            update(providerID) { $0 = Entry(models: models, isLoading: false, errorMessage: nil) }
            fillDefaultModel(providerID, from: models)
        case let .failure(error):
            update(providerID) {
                $0.isLoading = false
                $0.errorMessage = userMessage(for: error)
            }
        }
    }

    /// An entry saved without a default model (a new one, before its list was known) gets the first model listed.
    private func fillDefaultModel(_ providerID: UUID, from models: [String]) {
        guard var config = settings.provider(providerID), let first = models.first,
              config.defaultModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let apiKey = try? settings.apiKey(for: providerID) ?? ""
        else { return }
        config.defaultModel = first
        try? settings.save(config, apiKey: apiKey)
    }

    private func credentials(_ config: ProviderConfig, apiKey: String?) -> Credentials {
        Credentials(kind: config.kind, baseURL: config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                    apiKey: (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func update(_ providerID: UUID, _ change: (inout Entry) -> Void) {
        var entry = entries[providerID] ?? Entry(models: nil, isLoading: false, errorMessage: nil)
        change(&entry)
        entries[providerID] = entry
        onChange?()
    }
}
