import Foundation

/// Sends one HTTP request and hands back the response as it arrives. Injected into providers so tests can replay
/// recorded responses; the app uses `URLSessionTransport`.
public protocol HTTPTransport: Sendable {
    /// Throws `URLError` when no response arrives. Cancelling the calling task tears the request down.
    func send(_ request: URLRequest) async throws -> HTTPStreamResponse
}

public struct HTTPStreamResponse: Sendable {
    public var status: Int
    /// Header names in lower case.
    public var headers: [String: String]
    /// The body in chunks as they arrive. Cancelling the task reading it ends the request.
    public var body: AsyncThrowingStream<Data, Error>
    /// Ends the request when the reader gives up on the body without reading it to the end.
    public var cancel: @Sendable () -> Void

    public init(status: Int, headers: [String: String], body: AsyncThrowingStream<Data, Error>,
                cancel: @escaping @Sendable () -> Void = {}) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { $1 })
        self.body = body
        self.cancel = cancel
    }
}

/// The production transport.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> HTTPStreamResponse {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var headers: [String: String] = [:]
        for case let (name as String, value as String) in http.allHeaderFields {
            headers[name.lowercased()] = value
        }
        let task = bytes.task
        let reader = LineChunkReader(bytes.makeAsyncIterator())
        // `unfolding` reads in the consumer's task, so cancelling it cancels the URLSession task too.
        return HTTPStreamResponse(status: http.statusCode, headers: headers,
                                  body: AsyncThrowingStream(unfolding: { try await reader.next() }),
                                  cancel: { task.cancel() })
    }
}

/// Groups the byte-by-byte `AsyncBytes` into line-sized chunks. Only ever used by one task at a time.
private final class LineChunkReader: @unchecked Sendable {
    private var iterator: URLSession.AsyncBytes.AsyncIterator

    init(_ iterator: URLSession.AsyncBytes.AsyncIterator) {
        self.iterator = iterator
    }

    func next() async throws -> Data? {
        var chunk = Data()
        while let byte = try await iterator.next() {
            chunk.append(byte)
            if byte == UInt8(ascii: "\n") || chunk.count >= 4096 { return chunk }
        }
        return chunk.isEmpty ? nil : chunk
    }
}
