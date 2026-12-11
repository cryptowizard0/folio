import Foundation

extension ProviderEventDecoder {
    /// Sends a plain (non-streaming) request and decodes its JSON answer. Failures come out as `LLMError` (non-2xx
    /// responses mapped like the chat stream's) or `CancellationError`.
    static func fetchJSON<T: Decodable>(_ type: T.Type, _ request: URLRequest, transport: any HTTPTransport)
        async throws -> T {
        do {
            let response = try await transport.send(request)
            var data = Data()
            for try await chunk in response.body {
                data.append(chunk)
                if data.count > 1 << 24 { throw LLMError.invalidResponse("the response is too large") }
            }
            try Task.checkCancellation()
            guard (200 ..< 300).contains(response.status) else {
                throw Self.error(status: response.status, headers: response.headers, body: data)
            }
            do {
                return try JSONDecoder().decode(type, from: data)
            } catch {
                throw LLMError.invalidResponse("malformed JSON: \(String(decoding: data.prefix(200), as: UTF8.self))")
            }
        } catch {
            throw providerError(error)
        }
    }
}
