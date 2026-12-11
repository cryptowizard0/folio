import Foundation

/// One model service the user has set up in Settings (docs/ai.md §3.2): there can be several, even of the same kind.
/// Its API key isn't part of it; that lives in an `APIKeyStore` under the same `id`.
public struct ProviderConfig: Codable, Identifiable, Sendable, Hashable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case anthropic
        case openAICompatible
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    /// As typed. Anthropic: optional, up to the host (`https://api.anthropic.com`). OpenAI-compatible: up to and
    /// including the API version (`https://api.openai.com/v1`).
    public var baseURL: String
    /// The model a conversation with this provider starts with.
    public var defaultModel: String

    public init(id: UUID = UUID(), name: String, kind: Kind, baseURL: String = "", defaultModel: String) {
        self.id = id
        self.name = name
        self.kind = kind
        self.baseURL = baseURL
        self.defaultModel = defaultModel
    }
}

/// What differs between the kinds of provider, in one place for Settings, the sidebar and `makeProvider`.
extension ProviderConfig.Kind {
    /// The kind's name in the app; also a new entry's name until the user changes it.
    public var displayName: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAICompatible: "OpenAI 兼容"
        }
    }

    /// Where requests go when the entry's base URL is left empty; `nil` when it must be given.
    public var defaultBaseURL: URL? {
        switch self {
        case .anthropic: AnthropicProvider.defaultBaseURL
        case .openAICompatible: nil
        }
    }

    public var requiresBaseURL: Bool { defaultBaseURL == nil }

    /// What the base URL field shows when it's empty: the default, or a typical one.
    public var baseURLPlaceholder: String {
        defaultBaseURL?.absoluteString ?? "https://api.openai.com/v1"
    }

    /// Anthropic always wants a key; OpenAI-compatible services may not (a local model).
    public var requiresAPIKey: Bool { self == .anthropic }

    /// Common model IDs offered next to the model field; any other ID can be typed (services list their models in
    /// different formats, so nothing is fetched).
    public var modelPresets: [String] {
        switch self {
        case .anthropic: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2"]
        case .openAICompatible: ["gpt-5", "gpt-5-mini", "deepseek-chat", "deepseek-reasoner"]
        }
    }
}

/// A provider entry and a model ID: what a request is sent to.
public struct ModelChoice: Codable, Sendable, Hashable {
    public var providerID: UUID
    public var model: String

    public init(providerID: UUID, model: String) {
        self.providerID = providerID
        self.model = model
    }
}

/// The provider entries and the global default (provider + model), kept in this Mac's UserDefaults (not synced), and
/// their API keys, kept in an `APIKeyStore`. Settings edits it; the AI sidebar reads it. Reports every change through
/// `onChange`.
@MainActor
public final class ProviderSettings {
    private static let providersKey = "ai.providers"
    private static let defaultChoiceKey = "ai.defaultChoice"

    /// In the order they were added.
    public private(set) var providers: [ProviderConfig]
    public let keys: any APIKeyStore
    public var onChange: (@MainActor () -> Void)?

    private let defaults: UserDefaults
    private var storedDefault: ModelChoice?

    public init(defaults: UserDefaults = .standard, keys: any APIKeyStore) {
        self.defaults = defaults
        self.keys = keys
        providers = Self.decode([ProviderConfig].self, defaults.data(forKey: Self.providersKey)) ?? []
        storedDefault = Self.decode(ModelChoice.self, defaults.data(forKey: Self.defaultChoiceKey))
    }

    public func provider(_ id: UUID) -> ProviderConfig? {
        providers.first { $0.id == id }
    }

    /// What a new conversation uses: the chosen default while its provider exists, otherwise the first provider and
    /// its default model. `nil` when no provider is set up. A blank model means the provider's default model.
    public var defaultChoice: ModelChoice? {
        if let storedDefault, let provider = provider(storedDefault.providerID) {
            let model = storedDefault.model.trimmingCharacters(in: .whitespacesAndNewlines)
            return ModelChoice(providerID: provider.id, model: model.isEmpty ? provider.defaultModel : model)
        }
        return providers.first.map { ModelChoice(providerID: $0.id, model: $0.defaultModel) }
    }

    public func setDefault(_ choice: ModelChoice?) {
        storedDefault = choice
        defaults.set(choice.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.defaultChoiceKey)
        onChange?()
    }

    /// Adds the entry, or replaces the one with the same `id`, and stores its key (an empty key removes it).
    public func save(_ config: ProviderConfig, apiKey: String) throws {
        try keys.setKey(apiKey, for: config.id)
        if let index = providers.firstIndex(where: { $0.id == config.id }) {
            providers[index] = config
        } else {
            providers.append(config)
        }
        storeProviders()
    }

    /// Removes the entry and its API key.
    public func remove(_ id: UUID) throws {
        try keys.removeKey(for: id)
        providers.removeAll { $0.id == id }
        if storedDefault?.providerID == id {
            storedDefault = nil
            defaults.removeObject(forKey: Self.defaultChoiceKey)
        }
        storeProviders()
    }

    public func apiKey(for providerID: UUID) throws -> String? {
        try keys.key(for: providerID)
    }

    private func storeProviders() {
        defaults.set(try? JSONEncoder().encode(providers), forKey: Self.providersKey)
        onChange?()
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
