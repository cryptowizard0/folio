import Foundation

struct ServerSentEvent: Equatable {
    var name: String?
    var data: String
}

/// Incremental parser for `text/event-stream` (the subset model services use: `event:`, `data:`, comments).
/// Bytes can arrive split anywhere, including inside a line or a UTF-8 character.
struct ServerSentEventParser {
    private var buffer = Data()
    private var name: String?
    private var dataLines: [String] = []

    mutating func feed(_ chunk: Data) -> [ServerSentEvent] {
        buffer.append(chunk)
        var events: [ServerSentEvent] = []
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex ..< newline]
            buffer.removeSubrange(buffer.startIndex ... newline)
            if let event = take(line) { events.append(event) }
        }
        return events
    }

    /// The body ended: flush whatever is left.
    mutating func finish() -> [ServerSentEvent] {
        var events: [ServerSentEvent] = []
        if !buffer.isEmpty, let event = take(buffer) { events.append(event) }
        buffer.removeAll()
        if let event = dispatch() { events.append(event) }
        return events
    }

    private mutating func take(_ bytes: Data) -> ServerSentEvent? {
        var line = String(decoding: bytes, as: UTF8.self)
        if line.hasSuffix("\r") { line.removeLast() }
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil } // comment / keep-alive
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }
        switch field {
        case "event": name = String(value)
        case "data": dataLines.append(String(value))
        default: break
        }
        return nil
    }

    private mutating func dispatch() -> ServerSentEvent? {
        defer {
            name = nil
            dataLines = []
        }
        guard !dataLines.isEmpty else { return nil }
        return ServerSentEvent(name: name, data: dataLines.joined(separator: "\n"))
    }
}
