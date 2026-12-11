import Foundation

/// A model service the app talks to directly with the user's own API key (docs/dev/ai.md §3.2).
///
/// Cancelling the task that iterates the stream ends the stream and the HTTP request under it, and the stream ends
/// with `CancellationError`. Deliberately no tool calls, structured output or embeddings (ADR-0003).
public protocol LLMProvider: Sendable {
    func stream(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error>
}

public struct ChatRequest: Sendable, Equatable {
    public var model: String
    public var system: String
    public var messages: [ChatMessage]
    /// `nil` lets the provider decide whether to send a default.
    public var maxTokens: Int?

    public init(model: String, system: String, messages: [ChatMessage], maxTokens: Int? = nil) {
        self.model = model
        self.system = system
        self.messages = messages
        self.maxTokens = maxTokens
    }
}

public struct ChatMessage: Sendable, Equatable {
    public enum Role: String, Sendable, Equatable {
        case user, assistant
    }

    public var role: Role
    public var text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }

    public static func user(_ text: String) -> Self { .init(role: .user, text: text) }
    public static func assistant(_ text: String) -> Self { .init(role: .assistant, text: text) }
}

public enum ChatEvent: Sendable, Equatable {
    case textDelta(String)
    case done(StopReason, Usage?)
}

/// Why the model stopped writing.
public enum StopReason: Sendable, Equatable {
    /// It finished its answer.
    case completed
    /// It hit the maximum output length; the answer is cut off.
    case maxTokens
    /// It declined to answer (refusal, content filter).
    case refused
}

public struct Usage: Sendable, Equatable {
    public var inputTokens: Int?
    public var outputTokens: Int?

    public init(inputTokens: Int?, outputTokens: Int?) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }
}

/// Every provider's failures, mapped to the few cases the app can explain to the user.
public enum LLMError: Error, Sendable, Equatable {
    /// The API key is missing, invalid or not allowed to use this model.
    case unauthorized
    /// Too many requests; retry after the suggested interval when the service gave one.
    case rateLimited(retryAfter: TimeInterval?)
    /// The request doesn't fit in the model's context window.
    case contextTooLong
    /// The service answered with something that isn't the expected SSE/JSON.
    case invalidResponse(String)
    /// The request didn't get an answer (offline, DNS, TLS, timeout…).
    case network(URLError)
    /// The service reported an error of its own.
    case server(status: Int, message: String)
}
