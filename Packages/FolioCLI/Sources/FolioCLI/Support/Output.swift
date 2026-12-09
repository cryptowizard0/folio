import Foundation

/// Where a command's results and diagnostics go (spec #16 output protocol):
/// - results go to stdout: human-readable text by default, or exactly one JSON document with `--json`;
/// - diagnostics (progress, warnings) and errors go to stderr, so stdout stays parseable.
///
/// Commands get one from their `GlobalOptions` (`global.output`) and call `emit` once with their result.
public struct Output: Sendable {
    /// `--json` was given.
    public let json: Bool

    public init(json: Bool) {
        self.json = json
    }

    /// Prints the command's result: `value` as JSON with `--json`, otherwise `human()` as text (a trailing newline
    /// is added if missing; an empty string prints nothing).
    public func emit<T: Encodable>(_ value: T, human: () -> String) throws {
        if json {
            Self.write(try Self.encode(value) + "\n", to: .standardOutput)
        } else {
            let text = human()
            guard !text.isEmpty else { return }
            Self.write(text.hasSuffix("\n") ? text : text + "\n", to: .standardOutput)
        }
    }

    /// A diagnostic line on stderr (both modes). Never use stdout for these.
    public func diagnostic(_ message: String) {
        Self.write(message.hasSuffix("\n") ? message : message + "\n", to: .standardError)
    }

    /// Prints `error` to stderr: `{"error": {...}}` with `--json`, `error:` / `hint:` lines otherwise.
    func report(_ error: CLIError) {
        if json {
            let text = (try? Self.encode(ErrorDocument(error: error))) ?? #"{"error":{"code":"internal_error"}}"#
            Self.write(text + "\n", to: .standardError)
        } else {
            var text = "error: \(error.message)\n"
            if case .array(let candidates)? = error.details["candidates"] {
                for case .object(let candidate) in candidates {
                    if case .string(let id)? = candidate["id"] { text += "  \(id)\n" }
                }
            }
            if let hint = error.hint { text += "hint: \(hint)\n" }
            Self.write(text, to: .standardError)
        }
    }

    // MARK: - Encoding

    /// Pretty-printed, sorted keys, ISO 8601 dates (UTC, seconds), slashes unescaped.
    public static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func write(_ text: String, to handle: FileHandle) {
        try? handle.write(contentsOf: Data(text.utf8))
    }

    /// `{"error": {"code", "message", "hint", …details}}`.
    private struct ErrorDocument: Encodable {
        let error: CLIError

        func encode(to encoder: any Encoder) throws {
            var fields = error.details
            fields["code"] = .string(error.code.rawValue)
            fields["message"] = .string(error.message)
            fields["hint"] = error.hint.map(JSONValue.string) ?? .null
            var container = encoder.singleValueContainer()
            try container.encode(["error": JSONValue.object(fields)])
        }
    }
}
