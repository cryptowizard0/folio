import Foundation

/// Any service speaking OpenAI's chat-completions protocol over SSE: OpenAI, DeepSeek, Kimi, OpenRouter, and local
/// servers (Ollama, LM Studio) on `localhost`.
public struct OpenAICompatibleProvider: LLMProvider {
    private let baseURL: URL
    private let apiKey: String
    private let transport: any HTTPTransport

    /// - Parameters:
    ///   - baseURL: Up to and including the API version, as these services document it (`https://api.openai.com/v1`,
    ///     `https://openrouter.ai/api/v1`, `http://localhost:11434/v1`); `chat/completions` is appended.
    ///   - apiKey: Empty for servers that don't need one; then no `Authorization` header is sent.
    public init(baseURL: URL, apiKey: String, transport: any HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.transport = transport
    }

    public func stream(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        OpenAIDecoder.makeStream(transport: transport, request: urlRequest(for: request), decoder: OpenAIDecoder())
    }

    /// The IDs of the models the service offers (`GET models`), sorted alphabetically. Unfiltered: services mix chat
    /// models with others (embeddings, images) and don't mark which is which in a common way.
    public func models() async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "models"))
        request.httpMethod = "GET"
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization") }
        request.setValue("application/json", forHTTPHeaderField: "accept")
        let list = try await OpenAIDecoder.fetchJSON(ModelPage.self, request, transport: transport)
        return Set(list.data.map(\.id)).sorted()
    }

    private struct ModelPage: Decodable {
        struct Model: Decodable { var id: String }
        var data: [Model]
    }

    private func urlRequest(for request: ChatRequest) -> URLRequest {
        var urlRequest = URLRequest(url: baseURL.appending(path: "chat/completions"))
        urlRequest.httpMethod = "POST"
        if !apiKey.isEmpty { urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization") }
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "accept")
        var messages: [[String: String]] = []
        if !request.system.isEmpty { messages.append(["role": "system", "content": request.system]) }
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        var body: [String: Any] = ["model": request.model, "stream": true, "messages": messages]
        // Only when asked for: a default could exceed a smaller model's limit. And no `stream_options.include_usage`:
        // some compatible gateways reject it with 400.
        if let maxTokens = request.maxTokens { body["max_tokens"] = maxTokens }
        urlRequest.httpBody = try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return urlRequest
    }
}

private struct OpenAIDecoder: ProviderEventDecoder {
    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                var content: String?
                // `reasoning_content` (DeepSeek and others) is deliberately not decoded: thinking isn't shown.
            }

            var delta: Delta?
            var finish_reason: String?
        }

        struct TokenUsage: Decodable {
            var prompt_tokens: Int?
            var completion_tokens: Int?
        }

        struct ErrorBody: Decodable {
            var message: String?
            var code: Code?
            var type: String?
        }

        /// Gateways send the code as a string or a number.
        enum Code: Decodable {
            case text(String), number(Int)

            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let number = try? container.decode(Int.self) { self = .number(number) } else {
                    self = .text(try container.decode(String.self))
                }
            }
        }

        var choices: [Choice]?
        var usage: TokenUsage?
        var error: ErrorBody?
    }

    private var stopReason: StopReason?
    private var usage: Usage?

    mutating func decode(_ event: ServerSentEvent) throws -> [ChatEvent] {
        if event.data.trimmingCharacters(in: .whitespaces) == "[DONE]" {
            return [.done(stopReason ?? .completed, usage)]
        }
        let chunk = try Self.decodeJSON(Chunk.self, from: event.data)
        if let error = chunk.error { throw Self.streamError(error) }
        if let tokens = chunk.usage {
            usage = Usage(inputTokens: tokens.prompt_tokens, outputTokens: tokens.completion_tokens)
        }
        var events: [ChatEvent] = []
        for choice in chunk.choices ?? [] {
            if let text = choice.delta?.content, !text.isEmpty { events.append(.textDelta(text)) }
            if let reason = choice.finish_reason { stopReason = Self.stopReason(reason) }
        }
        return events
    }

    /// Some servers close the stream without `[DONE]`; a finish reason is enough to know the answer is whole.
    func bodyEnded() throws -> ChatEvent {
        guard let stopReason else { throw LLMError.invalidResponse("the stream ended before a finish reason") }
        return .done(stopReason, usage)
    }

    private static func stopReason(_ reason: String) -> StopReason {
        switch reason {
        case "length": .maxTokens
        case "content_filter": .refused
        default: .completed // stop, tool_calls, function_call…
        }
    }

    static func error(status: Int, headers: [String: String], body: Data) -> LLMError {
        let (code, message) = errorObject(in: body)
        switch status {
        case 401, 403: return .unauthorized
        case 429: return .rateLimited(retryAfter: retryAfter(headers))
        case 413: return .contextTooLong
        case 400 ..< 500 where code == "context_length_exceeded" || saysContextTooLong(message): return .contextTooLong
        default: return .server(status: status, message: self.message(message, orBody: body))
        }
    }

    /// An error sent as an event after the stream started (the HTTP status was already 200).
    private static func streamError(_ error: Chunk.ErrorBody) -> LLMError {
        let code: String? = switch error.code {
        case let .text(text)?: text
        case let .number(number)?: String(number)
        case nil: error.type
        }
        if code == "context_length_exceeded" || saysContextTooLong(error.message) { return .contextTooLong }
        let status = code.flatMap(Int.init) ?? 500
        switch status {
        case 401, 403: return .unauthorized
        case 429: return .rateLimited(retryAfter: nil)
        default: return .server(status: status, message: error.message ?? code ?? "Unknown error")
        }
    }
}
