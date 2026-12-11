import Foundation
import FolioAI
import Testing

/// Replays recorded HTTP responses in order and records every request it was sent. Never touches the network.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    enum Reply: Sendable {
        /// A complete response; the body is delivered in chunks of `chunkSize` bytes (to exercise split lines and
        /// split UTF-8 characters).
        case response(status: Int, headers: [String: String], body: String, chunkSize: Int)
        /// The request fails before any response arrives.
        case failure(URLError)
        /// A 200 response whose body the test feeds by hand through the `LiveBody`.
        case live(LiveBody)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var recorded: [URLRequest] = []

    init(_ replies: [Reply]) { self.replies = replies }

    var requests: [URLRequest] { lock.withLock { recorded } }

    /// The JSON bodies of the requests sent so far.
    var bodies: [[String: Any]] {
        requests.map { try! JSONSerialization.jsonObject(with: $0.httpBody!) as! [String: Any] }
    }

    func send(_ request: URLRequest) async throws -> HTTPStreamResponse {
        let reply: Reply = lock.withLock {
            recorded.append(request)
            precondition(!replies.isEmpty, "FakeTransport ran out of replies")
            return replies.removeFirst()
        }
        switch reply {
        case let .response(status, headers, body, chunkSize):
            let bytes = Array(body.utf8)
            let chunks = stride(from: 0, to: bytes.count, by: chunkSize).map {
                Data(bytes[$0 ..< min($0 + chunkSize, bytes.count)])
            }
            let stream = AsyncThrowingStream<Data, Error> { continuation in
                for chunk in chunks { continuation.yield(chunk) }
                continuation.finish()
            }
            return HTTPStreamResponse(status: status, headers: headers, body: stream)
        case let .failure(error):
            throw error
        case let .live(live):
            return HTTPStreamResponse(status: 200, headers: [:], body: live.stream, cancel: { live.finish() })
        }
    }
}

extension FakeTransport.Reply {
    static func sse(_ body: String, chunkSize: Int = 7) -> Self {
        .response(status: 200, headers: ["content-type": "text/event-stream"], body: body, chunkSize: chunkSize)
    }

    static func json(_ body: String, chunkSize: Int = 64) -> Self {
        .response(status: 200, headers: ["content-type": "application/json"], body: body, chunkSize: chunkSize)
    }

    static func error(_ status: Int, _ body: String, headers: [String: String] = [:]) -> Self {
        .response(status: status, headers: headers, body: body, chunkSize: 1024)
    }
}

/// A response body the test writes to while the conversation is reading it.
final class LiveBody: @unchecked Sendable {
    let stream: AsyncThrowingStream<Data, Error>
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation
    private let lock = NSLock()
    private var terminated = false

    init() {
        (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            lock.withLock { self.terminated = true }
        }
    }

    func send(_ text: String) { continuation.yield(Data(text.utf8)) }

    func finish() { continuation.finish() }

    /// Whether whoever was reading the body let go of it (the underlying request was torn down).
    var wasTerminated: Bool { lock.withLock { terminated } }
}

/// Waits (without relying on wall-clock time) until `condition` holds.
@MainActor
func eventually(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0 ..< 10_000 {
        if condition() { return }
        await Task.yield()
    }
    Issue.record("condition never became true", sourceLocation: sourceLocation)
}
