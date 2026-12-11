import Foundation

/// What differs between providers once the request is sent: how SSE events become `ChatEvent`s and how error
/// responses map to `LLMError`.
protocol ProviderEventDecoder: Sendable {
    /// The events to emit for one SSE event. A `.done` ends the stream; whatever follows it is not read.
    mutating func decode(_ event: ServerSentEvent) throws -> [ChatEvent]
    /// The body ended before a `.done`: the final event, or `LLMError.invalidResponse` if the answer is incomplete.
    mutating func bodyEnded() throws -> ChatEvent
    /// Maps a non-2xx response.
    static func error(status: Int, headers: [String: String], body: Data) -> LLMError
}

extension ProviderEventDecoder {
    static func makeStream(transport: any HTTPTransport, request: URLRequest, decoder: Self)
        -> AsyncThrowingStream<ChatEvent, Error> {
        let stream = ProviderStream(transport: transport, request: request, decoder: decoder)
        // `unfolding` runs every read in the consumer's task: cancelling that task cancels the HTTP request.
        return AsyncThrowingStream(unfolding: { try await stream.next() })
    }
}

/// Drives one request: sends it lazily on the first read, parses SSE, and translates failures to `LLMError` (or
/// `CancellationError`). Only ever read by one task at a time, which is what makes `@unchecked Sendable` safe.
private final class ProviderStream<Decoder: ProviderEventDecoder>: @unchecked Sendable {
    private let transport: any HTTPTransport
    private let request: URLRequest
    private var decoder: Decoder
    private var parser = ServerSentEventParser()
    private var body: AsyncThrowingStream<Data, Error>.AsyncIterator?
    private var cancelRequest: (@Sendable () -> Void)?
    private var pending: [ChatEvent] = []
    private var finished = false

    init(transport: any HTTPTransport, request: URLRequest, decoder: Decoder) {
        self.transport = transport
        self.request = request
        self.decoder = decoder
    }

    /// The consumer let go of the stream (finished, failed, or its task was cancelled between two reads, when no
    /// read is in flight to notice): make sure the request doesn't keep running.
    deinit {
        cancelRequest?()
    }

    func next() async throws -> ChatEvent? {
        do {
            return try await produce()
        } catch {
            finished = true
            throw providerError(error)
        }
    }

    private func produce() async throws -> ChatEvent? {
        while true {
            try Task.checkCancellation()
            if !pending.isEmpty {
                let event = pending.removeFirst()
                if case .done = event {
                    finished = true
                    pending = []
                }
                return event
            }
            if finished { return nil }
            if body == nil {
                body = try await open()
            }
            if let chunk = try await body!.next() {
                for event in parser.feed(chunk) {
                    pending += try decoder.decode(event)
                }
            } else {
                // A body stream that ends because its reader was cancelled is not a finished answer.
                try Task.checkCancellation()
                for event in parser.finish() {
                    pending += try decoder.decode(event)
                }
                if !pending.contains(where: { if case .done = $0 { true } else { false } }) {
                    pending.append(try decoder.bodyEnded())
                }
            }
        }
    }

    private func open() async throws -> AsyncThrowingStream<Data, Error>.AsyncIterator {
        let response = try await transport.send(request)
        guard (200 ..< 300).contains(response.status) else {
            var data = Data()
            for try await chunk in response.body {
                data.append(chunk)
                if data.count > 1 << 16 { break }
            }
            try Task.checkCancellation()
            throw Decoder.error(status: response.status, headers: response.headers, body: data)
        }
        cancelRequest = response.cancel
        return response.body.makeAsyncIterator()
    }
}

/// Any failure while talking to a provider, as callers see it: `LLMError`, or `CancellationError`.
func providerError(_ error: Error) -> Error {
    if error is CancellationError || Task.isCancelled { return CancellationError() }
    switch error {
    case let error as LLMError: return error
    case let error as URLError: return error.code == .cancelled ? CancellationError() : LLMError.network(error)
    default: return LLMError.invalidResponse(String(describing: error))
    }
}

// MARK: - Helpers shared by the decoders

extension ProviderEventDecoder {
    static func decodeJSON<T: Decodable>(_ type: T.Type, from data: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: Data(data.utf8))
        } catch {
            throw LLMError.invalidResponse("malformed JSON in the event stream: \(data.prefix(200))")
        }
    }

    /// `Retry-After` in seconds (the HTTP-date form is rare for these APIs and is ignored).
    static func retryAfter(_ headers: [String: String]) -> TimeInterval? {
        headers["retry-after"].flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// The `error` object of a JSON error body: `{"error": {"type", "code", "message"}}` or `{"error": "message"}`.
    static func errorObject(in body: Data) -> (type: String?, message: String?) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return (nil, nil) }
        if let message = json["error"] as? String { return (nil, message) }
        let error = json["error"] as? [String: Any] ?? json
        let type = (error["code"] as? String) ?? (error["type"] as? String)
        return (type, error["message"] as? String)
    }

    static func message(_ message: String?, orBody body: Data) -> String {
        if let message, !message.isEmpty { return message }
        return String(decoding: body.prefix(500), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether an error message says the prompt doesn't fit in the context window. Services word this differently.
    static func saysContextTooLong(_ message: String?) -> Bool {
        guard let message = message?.lowercased() else { return false }
        return ["too long", "context length", "context window", "context limit", "maximum context"]
            .contains { message.contains($0) }
    }
}
