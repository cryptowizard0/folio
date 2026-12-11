import Foundation

/// What to tell the user about a failure of the AI features (Settings' connection test, the AI sidebar), in words
/// they can act on. Errors FolioAI doesn't know fall back to their localized description.
public func userMessage(for error: any Error) -> String {
    switch error {
    case let error as LLMError: error.userMessage
    case let error as ConversationError: error.userMessage
    case let error as ProviderConfigError: error.userMessage
    case is CancellationError: "已取消。"
    default: error.localizedDescription
    }
}

extension LLMError {
    public var userMessage: String {
        switch self {
        case .unauthorized:
            return "API key 无效，或者没有权限使用这个模型。"
        case let .rateLimited(retryAfter?):
            return "请求太频繁，被服务商限流了，请 \(Self.duration(retryAfter))后再试。"
        case .rateLimited(nil):
            return "请求太频繁，被服务商限流了，请稍后再试。"
        case .contextTooLong:
            return "内容超出了模型的上下文长度。"
        case .invalidResponse:
            return "服务返回的内容无法识别，请检查 base URL 是否指向 Anthropic 或 OpenAI 兼容的接口。"
        case let .network(error):
            return Self.networkMessage(error)
        case let .server(404, message):
            return "服务端返回 404，找不到这个接口或模型，请检查 base URL 和模型 ID。（\(Self.excerpt(message))）"
        case let .server(status, message):
            return "服务端出错（HTTP \(status)）：\(Self.excerpt(message))"
        }
    }

    private static func networkMessage(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            "网络不通：这台 Mac 没有连上网络。"
        case .timedOut:
            "网络不通：连接服务超时了。"
        case .cannotFindHost, .dnsLookupFailed:
            "网络不通：找不到服务器，请检查 base URL。"
        case .cannotConnectToHost:
            "网络不通：连不上服务器，请检查 base URL 和端口；本地模型要先启动。"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired:
            "网络不通：无法和服务器建立安全连接。"
        case .appTransportSecurityRequiresSecureConnection:
            "这个地址需要用 https://。"
        default:
            "网络不通：\(error.localizedDescription)"
        }
    }

    /// "20 秒" or, from a minute up, whole minutes rounded up.
    private static func duration(_ seconds: TimeInterval) -> String {
        let seconds = max(1, Int(seconds.rounded(.up)))
        return seconds < 60 ? "\(seconds) 秒" : "\((seconds + 59) / 60) 分钟"
    }

    private static func excerpt(_ message: String) -> String {
        let message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.count > 200 ? message.prefix(200) + "…" : message
    }
}

extension ConversationError {
    public var userMessage: String {
        switch self {
        case .noteTooLong: "这篇 Note 太长，超出了模型的上下文长度。"
        case .conversationTooLong: "对话过长，请清空后重试。"
        case let .provider(error): error.userMessage
        }
    }
}

extension ProviderConfigError {
    public var userMessage: String {
        switch self {
        case .missingBaseURL: "请填写 base URL。"
        case .invalidBaseURL: "base URL 不是有效的地址，应该以 https:// 开头。"
        case .insecureBaseURL: "只有本机（localhost）的地址可以用 http://，其他地址请用 https://。"
        case .missingAPIKey: "请填写 API key。"
        case .missingModel: "请填写模型 ID。"
        case .unknownProvider: "这个 Provider 已被删除，请在设置里重新选择。"
        }
    }
}
