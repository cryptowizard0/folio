import Foundation

/// What's wrong with a provider entry, found before any request is sent.
public enum ProviderConfigError: Error, Sendable, Equatable {
    /// OpenAI-compatible entries need a base URL.
    case missingBaseURL
    /// Not an `http(s)://host/…` URL.
    case invalidBaseURL
    /// Plain HTTP to anything but this Mac: notes would cross the network unencrypted (only `localhost` is allowed).
    case insecureBaseURL
    /// Anthropic entries need an API key.
    case missingAPIKey
    case missingModel
    /// No entry with this `id` (it was removed).
    case unknownProvider
}

extension ProviderConfig {
    /// Why the entry can't be used with this key, or `nil` if it can.
    public func problem(apiKey: String?) -> ProviderConfigError? {
        do {
            _ = try endpoint()
            _ = try usableKey(apiKey)
            if defaultModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .missingModel }
            return nil
        } catch {
            return error
        }
    }

    /// The provider to send requests to. `apiKey` may be empty for OpenAI-compatible entries.
    public func makeProvider(apiKey: String?, transport: any HTTPTransport = URLSessionTransport())
        throws(ProviderConfigError) -> any LLMProvider {
        let baseURL = try endpoint()
        let key = try usableKey(apiKey)
        switch kind {
        case .anthropic:
            return AnthropicProvider(apiKey: key, baseURL: baseURL, transport: transport)
        case .openAICompatible:
            return OpenAICompatibleProvider(baseURL: baseURL, apiKey: key, transport: transport)
        }
    }

    /// The base URL to hand the provider: the kind's default when none is given.
    fileprivate func endpoint() throws(ProviderConfigError) -> URL {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        if text.isEmpty {
            guard let url = kind.defaultBaseURL else { throw .missingBaseURL }
            return url
        }
        // AnthropicProvider appends `v1/messages`, so an Anthropic URL copied with its version must lose it.
        if kind == .anthropic, text.hasSuffix("/v1") { text.removeLast(3) }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host(), !host.isEmpty
        else { throw .invalidBaseURL }
        if scheme == "http", !Self.isLoopback(host) { throw .insecureBaseURL }
        return url
    }

    fileprivate func usableKey(_ apiKey: String?) throws(ProviderConfigError) -> String {
        let key = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if kind.requiresAPIKey, key.isEmpty { throw .missingAPIKey }
        return key
    }

    private static func isLoopback(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return host == "localhost" || host == "::1" || host.hasPrefix("127.")
    }
}

extension ProviderSettings {
    /// The provider for a saved entry, with its stored API key.
    public func makeProvider(_ providerID: UUID, transport: any HTTPTransport = URLSessionTransport()) throws -> any LLMProvider {
        guard let config = provider(providerID) else { throw ProviderConfigError.unknownProvider }
        return try config.makeProvider(apiKey: apiKey(for: providerID), transport: transport)
    }
}

/// The models a provider entry offers, asked of the service itself. Only the entry's credentials are sent.
public enum ModelList {
    /// Model IDs: OpenAI-compatible services' sorted alphabetically, Anthropic's in its own order (newest first).
    /// Throws `ProviderConfigError` (nothing sent), `LLMError`, or `CancellationError`. The entry needn't have a
    /// default model yet.
    public static func fetch(_ config: ProviderConfig, apiKey: String?,
                             transport: any HTTPTransport = URLSessionTransport()) async throws -> [String] {
        let baseURL = try config.endpoint()
        let key = try config.usableKey(apiKey)
        switch config.kind {
        case .anthropic:
            return try await AnthropicProvider(apiKey: key, baseURL: baseURL, transport: transport).models()
        case .openAICompatible:
            return try await OpenAICompatibleProvider(baseURL: baseURL, apiKey: key, transport: transport).models()
        }
    }
}

/// Settings' "Test connection": sends the smallest real request and stops at the first sign of an answer.
public enum ConnectionTest {
    /// Returns when the service starts answering. Throws `ProviderConfigError` (nothing sent), `LLMError`, or
    /// `CancellationError`.
    /// - Parameter model: The model to try; the entry's default model when `nil`.
    public static func run(_ config: ProviderConfig, apiKey: String?, model: String? = nil,
                           transport: any HTTPTransport = URLSessionTransport()) async throws {
        let provider = try config.makeProvider(apiKey: apiKey, transport: transport)
        let model = (model ?? config.defaultModel).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw ProviderConfigError.missingModel }
        let request = ChatRequest(model: model, system: "", messages: [.user("Reply with OK.")])
        // The first event proves the key, URL and model all work. Leaving the loop drops the stream, which tears the
        // request down, so the model doesn't write (and bill) a whole answer.
        for try await _ in provider.stream(request) { return }
    }
}
