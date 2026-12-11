import Foundation

/// Claude through the Anthropic Messages API, streamed over SSE.
public struct AnthropicProvider: LLMProvider {
    /// Sent when the request doesn't say: every current Claude model accepts it.
    public static let defaultMaxTokens = 4096
    /// Anthropic's own API. Other base URLs (gateways) go up to where `v1/messages` follows.
    public static let defaultBaseURL = URL(string: "https://api.anthropic.com")!

    private let apiKey: String
    private let baseURL: URL
    private let transport: any HTTPTransport

    public init(apiKey: String, baseURL: URL = defaultBaseURL,
                transport: any HTTPTransport = URLSessionTransport()) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.transport = transport
    }

    public func stream(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        AnthropicDecoder.makeStream(transport: transport, request: urlRequest(for: request), decoder: AnthropicDecoder())
    }

    /// The IDs of the models the API offers, newest first as it lists them. Follows the pages to the end.
    public func models() async throws -> [String] {
        var models: [String] = []
        var afterID: String?
        // A bound, so a gateway that keeps answering `has_more` can't loop forever.
        for _ in 0 ..< 50 {
            var query = [URLQueryItem(name: "limit", value: "1000")]
            if let afterID { query.append(URLQueryItem(name: "after_id", value: afterID)) }
            var request = URLRequest(url: baseURL.appending(path: "v1/models").appending(queryItems: query))
            request.httpMethod = "GET"
            setHeaders(on: &request)
            request.setValue("application/json", forHTTPHeaderField: "accept")
            let page = try await AnthropicDecoder.fetchJSON(ModelPage.self, request, transport: transport)
            models += page.data.map(\.id)
            guard page.has_more == true, let next = page.last_id, next != afterID else { break }
            afterID = next
        }
        return models
    }

    private struct ModelPage: Decodable {
        struct Model: Decodable { var id: String }
        var data: [Model]
        var has_more: Bool?
        var last_id: String?
    }

    private func setHeaders(on request: inout URLRequest) {
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    }

    private func urlRequest(for request: ChatRequest) -> URLRequest {
        var urlRequest = URLRequest(url: baseURL.appending(path: "v1/messages"))
        urlRequest.httpMethod = "POST"
        setHeaders(on: &urlRequest)
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "accept")
        var body: [String: Any] = [
            "model": request.model,
            "max_tokens": request.maxTokens ?? Self.defaultMaxTokens,
            "stream": true,
            "messages": request.messages.map { ["role": $0.role.rawValue, "content": $0.text] },
        ]
        if !request.system.isEmpty { body["system"] = request.system }
        urlRequest.httpBody = try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return urlRequest
    }
}

private struct AnthropicDecoder: ProviderEventDecoder {
    private struct Event: Decodable {
        struct Message: Decodable { var usage: TokenUsage? }
        struct Delta: Decodable {
            var type: String?
            var text: String?
            var stop_reason: String?
        }
        struct TokenUsage: Decodable {
            var input_tokens: Int?
            var output_tokens: Int?
        }
        struct ErrorBody: Decodable {
            var type: String?
            var message: String?
        }

        var type: String
        var message: Message?
        var delta: Delta?
        var usage: TokenUsage?
        var error: ErrorBody?
    }

    private var inputTokens: Int?
    private var outputTokens: Int?
    private var stopReason: StopReason = .completed

    mutating func decode(_ event: ServerSentEvent) throws -> [ChatEvent] {
        let decoded = try Self.decodeJSON(Event.self, from: event.data)
        switch decoded.type {
        case "message_start":
            inputTokens = decoded.message?.usage?.input_tokens ?? inputTokens
        case "content_block_delta":
            // Only text: `thinking_delta` and `signature_delta` belong to thinking blocks, which aren't shown.
            if decoded.delta?.type == "text_delta", let text = decoded.delta?.text, !text.isEmpty {
                return [.textDelta(text)]
            }
        case "message_delta":
            if let reason = decoded.delta?.stop_reason { stopReason = Self.stopReason(reason) }
            outputTokens = decoded.usage?.output_tokens ?? outputTokens
        case "message_stop":
            return [.done(stopReason, usage)]
        case "error":
            throw Self.streamError(type: decoded.error?.type, message: decoded.error?.message)
        default:
            break // ping, content_block_start/stop, and event types added later
        }
        return []
    }

    func bodyEnded() throws -> ChatEvent {
        throw LLMError.invalidResponse("the stream ended before message_stop")
    }

    private var usage: Usage? {
        inputTokens == nil && outputTokens == nil ? nil : Usage(inputTokens: inputTokens, outputTokens: outputTokens)
    }

    private static func stopReason(_ reason: String) -> StopReason {
        switch reason {
        case "max_tokens", "model_context_window_exceeded": .maxTokens
        case "refusal": .refused
        default: .completed // end_turn, stop_sequence, pause_turn…
        }
    }

    static func error(status: Int, headers: [String: String], body: Data) -> LLMError {
        let (type, message) = errorObject(in: body)
        switch status {
        case 401, 403: return .unauthorized
        case 429: return .rateLimited(retryAfter: retryAfter(headers))
        case 413: return .contextTooLong
        case 400 where saysContextTooLong(message): return .contextTooLong
        default:
            if type == "authentication_error" || type == "permission_error" { return .unauthorized }
            return .server(status: status, message: self.message(message, orBody: body))
        }
    }

    /// An `error` event sent after the stream started (the HTTP status was already 200).
    private static func streamError(type: String?, message: String?) -> LLMError {
        switch type {
        case "authentication_error", "permission_error": .unauthorized
        case "rate_limit_error": .rateLimited(retryAfter: nil)
        case "request_too_large": .contextTooLong
        case "invalid_request_error" where saysContextTooLong(message): .contextTooLong
        case "overloaded_error": .server(status: 529, message: message ?? "Overloaded")
        case "api_error": .server(status: 500, message: message ?? "Internal server error")
        default: .server(status: 500, message: message ?? type ?? "Unknown error")
        }
    }
}
