import Foundation
import Testing
import FolioAI

/// The production transport, run through a real `URLSession` whose loading is stubbed by `StubProtocol` (no network):
/// checks the providers are wired to it the way the app uses them.
@Suite("URLSession 传输：真实的 URLSession 读流式响应")
@MainActor
struct URLSessionTransportTests {
    @Test("OpenAI 兼容：请求原样发出，分块到达的 SSE 按顺序拼成回复")
    func streamsAReply() async throws {
        let host = "\(UUID().uuidString.lowercased()).test"
        StubProtocol.serve(host: host, status: 200, headers: ["Content-Type": "text/event-stream"],
                           body: Recording.openAI(["你好", "，", "世界"]), chunkSize: 5)
        let provider = OpenAICompatibleProvider(baseURL: URL(string: "https://\(host)/v1")!, apiKey: "sk-test",
                                                transport: URLSessionTransport(session: StubProtocol.session))

        var events: [ChatEvent] = []
        for try await event in provider.stream(ChatRequest(model: "gpt-5-mini", system: "", messages: [.user("hi")])) {
            events.append(event)
        }

        #expect(events == [.textDelta("你好"), .textDelta("，"), .textDelta("世界"), .done(.completed, nil)])
        let request = try #require(StubProtocol.request(host: host))
        #expect(request.url?.absoluteString == "https://\(host)/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = try #require(StubProtocol.body(host: host))
        #expect((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["model"] as? String == "gpt-5-mini")
    }

    @Test("Anthropic：错误状态码、响应头和错误体都能读到")
    func readsAnError() async throws {
        let host = "\(UUID().uuidString.lowercased()).test"
        StubProtocol.serve(host: host, status: 429, headers: ["Retry-After": "12"],
                           body: #"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#,
                           chunkSize: 1024)
        let config = ProviderConfig(name: "A", kind: .anthropic, baseURL: "https://\(host)", defaultModel: "claude-sonnet-5-5")

        await #expect(throws: LLMError.rateLimited(retryAfter: 12)) {
            try await ConnectionTest.run(config, apiKey: "sk-ant", transport: URLSessionTransport(session: StubProtocol.session))
        }
        #expect(StubProtocol.request(host: host)?.value(forHTTPHeaderField: "x-api-key") == "sk-ant")
    }

    @Test("连不上时是网络错误")
    func networkFailure() async throws {
        let host = "\(UUID().uuidString.lowercased()).test"
        StubProtocol.fail(host: host, with: URLError(.cannotConnectToHost))
        let config = ProviderConfig(name: "O", kind: .openAICompatible, baseURL: "https://\(host)/v1", defaultModel: "m")

        do {
            try await ConnectionTest.run(config, apiKey: "", transport: URLSessionTransport(session: StubProtocol.session))
            Issue.record("expected a network error")
        } catch let LLMError.network(error) {
            #expect(error.code == .cannotConnectToHost)
        }
    }
}

/// Answers requests to a registered host with a canned response, delivered in chunks.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    private struct Stub {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        var chunkSize = 1024
        var failure: URLError?
        var request: URLRequest?
        var requestBody: Data?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stubs: [String: Stub] = [:]

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }()

    static func serve(host: String, status: Int, headers: [String: String], body: String, chunkSize: Int) {
        lock.withLock {
            stubs[host] = Stub(status: status, headers: headers, body: Data(body.utf8), chunkSize: chunkSize)
        }
    }

    static func fail(host: String, with error: URLError) {
        lock.withLock { stubs[host] = Stub(failure: error) }
    }

    static func request(host: String) -> URLRequest? { lock.withLock { stubs[host]?.request } }
    static func body(host: String) -> Data? { lock.withLock { stubs[host]?.requestBody } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host() ?? ""
        let body = request.httpBody ?? request.httpBodyStream.map(Self.read)
        let stub: Stub? = Self.lock.withLock {
            Self.stubs[host]?.request = request
            Self.stubs[host]?.requestBody = body
            return Self.stubs[host]
        }
        guard let stub else { return client!.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)) }
        if let failure = stub.failure { return client!.urlProtocol(self, didFailWithError: failure) }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1",
                                       headerFields: stub.headers)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for start in stride(from: 0, to: stub.body.count, by: stub.chunkSize) {
            client!.urlProtocol(self, didLoad: stub.body.subdata(in: start ..< min(start + stub.chunkSize, stub.body.count)))
        }
        client!.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
