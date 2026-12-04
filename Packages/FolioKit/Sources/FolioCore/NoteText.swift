import Foundation

/// A Note file's text split into its front matter (kept byte-for-byte, never written by Folio)
/// and the body the user edits.
struct NoteText: Sendable, Equatable {
    /// The front matter block including both `---` fences and the newline after the closing fence; `""` if none.
    var frontMatter: String
    var body: String

    static let snippetLength = 120

    init(frontMatter: String, body: String) {
        self.frontMatter = frontMatter
        self.body = body
    }

    init(_ text: String) {
        guard let range = Self.frontMatterRange(in: text) else {
            self.init(frontMatter: "", body: text)
            return
        }
        self.init(frontMatter: String(text[range]), body: String(text[range.upperBound...]))
    }

    var text: String { frontMatter + body }

    /// The front matter's `tags` (or `tag`), the only field Folio reads: `tags: [a, "b"]`, a YAML list
    /// (`tags:` then `  - a` lines), or `tags: a, b` / `tags: a b`. Quotes and a leading `#` are dropped.
    var tags: [String] {
        var tags: [String] = []
        var inList = false
        for line in frontMatter.split(whereSeparator: \.isNewline).dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inList {
                if trimmed.hasPrefix("- ") {
                    tags.append(Self.tag(trimmed.dropFirst(2)))
                    continue
                }
                if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
                inList = false
            }
            guard line.first?.isWhitespace == false, let colon = line.firstIndex(of: ":"),
                  ["tags", "tag"].contains(line[..<colon].trimmingCharacters(in: .whitespaces).lowercased())
            else { continue }
            var value = Substring(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
            if value.isEmpty {
                inList = true
                continue
            }
            if value.hasPrefix("["), value.hasSuffix("]") { value = value.dropFirst().dropLast() }
            tags += value.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(Self.tag)
        }
        var seen = Set<String>()
        return tags.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func tag(_ raw: Substring) -> String {
        var tag = raw.trimmingCharacters(in: .whitespaces)
        tag = tag.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        while tag.hasPrefix("#") { tag.removeFirst() }
        return tag
    }

    /// The start of the body with whitespace collapsed, for note lists.
    var snippet: String {
        var result = ""
        var pendingSpace = false
        for character in body {
            if character.isWhitespace {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.append(" "); pendingSpace = false }
            result.append(character)
            if result.count >= Self.snippetLength { break }
        }
        return result
    }

    /// The range of a leading YAML block, including the newline after the closing fence: the first line is `---`,
    /// the block ends at a `---` or `...` line, and what's between looks like YAML (as Obsidian requires): at least
    /// one `key:` line, otherwise only list items, indented continuations, `#` comments and blank lines. A body
    /// that merely starts with a thematic break (`---`) is not front matter.
    private static func frontMatterRange(in text: String) -> Range<String.Index>? {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let first = lines.first, first.hasPrefix("---"), first.dropFirst(3).allSatisfy(\.isWhitespace) else {
            return nil
        }
        var hasKey = false
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                guard hasKey else { return nil }
                let end = line.endIndex
                return text.startIndex..<(end < text.endIndex ? text.index(after: end) : end)
            }
            if line.wholeMatch(of: yamlKeyLine) != nil {
                hasKey = true
            } else if !(trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("- ") || trimmed == "-"
                        || line.first?.isWhitespace == true) {
                return nil
            }
        }
        return nil
    }

    /// `key: value` or `key:` (a key is anything up to the colon that doesn't start with a space, `-` or `#`).
    private static var yamlKeyLine: Regex<Substring> { /[^\s#\-:][^:]*:(?:[ \t].*)?/ }
}
