import ArgumentParser
import FolioCore

/// `folio note get`: reads one Note straight from its file (a point command: no sync unless addressed by Title
/// alone). Returns the `revision` to pass back as `--if-match` when editing.
struct NoteGet: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Read a Note: its body (or part of it), metadata and revision.",
        discussion: """
            Line numbers (--outline, --lines) count lines of the body, front matter excluded; with --raw, of the \
            whole file. The revision is the SHA-256 of the file's bytes; pass it to edits as --if-match.
            """)

    @OptionGroup var global: GlobalOptions
    @OptionGroup var address: NoteAddressOptions

    @Flag(help: "Only the outline: each Markdown heading with its level and line number.")
    var outline = false

    @Option(help: ArgumentHelp("Only these lines, 1-based and inclusive: 10:20, 10: (to the end) or :20.", valueName: "start:end"))
    var lines: LineRange?

    @Flag(help: "The whole file, front matter included (read only).")
    var raw = false

    func validate() throws {
        if outline && lines != nil { throw ValidationError("Use either --outline or --lines, not both.") }
    }

    func run() throws {
        let session = try global.openVault()
        let id = try address.locate(in: session)
        let contents = try session.vault.contents(of: id)
        let text = raw ? contents.rawText : contents.body
        let allLines = NoteLines(text)

        var result = Result(note: NotePayload(contents.note), revision: contents.revision, raw: raw)
        let human: String
        if outline {
            let headings = allLines.outline
            result.outline = headings
            human = headings.map(\.humanLine).joined(separator: "\n")
        } else if let lines {
            let slice = allLines.slice(lines)
            result.content = slice.text
            result.lines = .init(start: slice.start, end: slice.end, total: allLines.count)
            human = slice.text
        } else {
            result.content = text
            human = text
        }
        try global.output.emit(result) { human }
    }

    struct Result: Encodable {
        let note: NotePayload
        let revision: String
        /// Whether `content` and line numbers are of the whole file (`--raw`) rather than the body.
        let raw: Bool
        var content: String?
        var lines: Lines?
        var outline: [NoteLines.Heading]?

        struct Lines: Encodable {
            let start: Int
            let end: Int
            /// Lines in the whole body (or file, with --raw).
            let total: Int
        }

        private enum CodingKeys: String, CodingKey { case revision, raw, content, lines, outline }

        /// The Note's fields at the top level, next to `revision`, `raw` and the requested part.
        func encode(to encoder: any Encoder) throws {
            try note.encode(to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(revision, forKey: .revision)
            try c.encode(raw, forKey: .raw)
            try c.encodeIfPresent(content, forKey: .content)
            try c.encodeIfPresent(lines, forKey: .lines)
            try c.encodeIfPresent(outline, forKey: .outline)
        }
    }
}

/// `--lines start:end` (1-based, inclusive; either side may be left out).
struct LineRange: ExpressibleByArgument, Sendable {
    let start: Int
    let end: Int?

    init?(argument: String) {
        let parts = argument.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let start = parts[0].isEmpty ? 1 : Int(parts[0])
        let end = parts[1].isEmpty ? nil : Int(parts[1])
        guard let start, start >= 1, parts[1].isEmpty || end != nil else { return nil }
        if let end, end < start { return nil }
        self.start = start
        self.end = end
    }
}

/// A Note's text as numbered lines (a final newline doesn't start another line).
struct NoteLines {
    let lines: [Substring]

    init(_ text: String) {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }
        self.lines = lines
    }

    var count: Int { lines.count }

    /// The lines in `range`, clamped to the text; `start` > `end` when nothing is left.
    func slice(_ range: LineRange) -> (text: String, start: Int, end: Int) {
        let end = min(range.end ?? count, count)
        guard range.start <= end else { return ("", range.start, end) }
        return (lines[(range.start - 1)..<end].joined(separator: "\n"), range.start, end)
    }

    struct Heading: Encodable {
        let level: Int
        let text: String
        /// 1-based.
        let line: Int

        /// `5    ## 下周`: the line number, then the heading indented by its level.
        var humanLine: String {
            "\(line)  \(String(repeating: "  ", count: level - 1))\(String(repeating: "#", count: level)) \(text)"
        }
    }

    /// ATX headings (`#` … `######`), outside fenced code blocks.
    var outline: [Heading] {
        var headings: [Heading] = []
        var fence: Substring?
        for (index, line) in lines.enumerated() {
            let trimmed = line.drop { $0 == " " }
            guard line.count - trimmed.count <= 3 else { continue } // indented code
            if let open = fence {
                if trimmed.hasPrefix(open), trimmed.allSatisfy({ $0 == open.first || $0 == " " }) { fence = nil }
                continue
            }
            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let run = trimmed.prefix { $0 == marker }
                if run.count >= 3 { fence = run; continue }
            }
            let hashes = trimmed.prefix { $0 == "#" }
            guard (1...6).contains(hashes.count) else { continue }
            let rest = trimmed.dropFirst(hashes.count)
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { continue }
            var text = rest.trimmingCharacters(in: .whitespaces)
            // A closing sequence of #s (preceded by a space) isn't part of the heading.
            if let closing = text.lastIndex(where: { $0 != "#" }), text[closing] == " " {
                text = String(text[..<closing]).trimmingCharacters(in: .whitespaces)
            } else if text.allSatisfy({ $0 == "#" }) {
                text = ""
            }
            headings.append(Heading(level: hashes.count, text: text, line: index + 1))
        }
        return headings
    }
}
