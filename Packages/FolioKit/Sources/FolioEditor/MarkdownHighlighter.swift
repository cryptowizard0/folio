import Foundation

/// The platform-independent half of the editor's syntax highlighting: a line-based state machine (no AST)
/// that says which ranges of the text are headings, list markers, quotes, code, emphasis and links.
/// The editor view turns the tokens into attributes.
///
/// Incremental: after each edit, `textDidChange` returns only the range that needs re-colouring: the edited
/// paragraph, or everything from there to the end when the edit opened or closed a code fence. The only state
/// kept between edits is the list of fence lines, so finding the state at any line costs O(number of fences).
///
/// All ranges are UTF-16 (`NSString`) ranges. Highlighting switches off above `maximumLength`.
public struct MarkdownHighlighter: Sendable {
    public enum Kind: Hashable, Sendable {
        case heading(level: Int)
        case quote
        /// `-`, `*`, `+`, `1.` and a task box `[ ]` / `[x]`.
        case listMarker
        /// A ```` ``` ```` / `~~~` line opening or closing a code block.
        case codeFence
        /// A line inside a fenced code block.
        case codeBlock
        case inlineCode
        case strong
        case emphasis
        case strikethrough
        /// The `[text]` part of a link or image, or an `<https://…>` autolink.
        case link
        /// The `(url)` part of a link or image.
        case linkTarget
    }

    public struct Token: Hashable, Sendable {
        public let kind: Kind
        public let range: NSRange
    }

    /// About 1 MB of text; above this the editor shows plain text.
    public static let maximumLength = 1_000_000

    private struct Fence: Hashable, Sendable {
        var location: Int
        let marker: unichar
        let count: Int
        let hasInfo: Bool

        func sameLine(as other: Fence) -> Bool {
            marker == other.marker && count == other.count && hasInfo == other.hasInfo
        }
    }

    /// Lines that look like code fences, in order. Whether each one opens or closes is decided on the fly.
    private var fences: [Fence] = []
    private var isEnabled = true

    public init() {}

    public static func isEnabled(forLength length: Int) -> Bool {
        length <= maximumLength
    }

    /// Updates the fence cache after `text` changed and returns the range to re-colour, or `nil` if
    /// highlighting is off for a text this long. `editedRange` is in the new text; `delta` is the change in length.
    public mutating func textDidChange(_ text: NSString, editedRange: NSRange, changeInLength delta: Int) -> NSRange? {
        guard Self.isEnabled(forLength: text.length) else {
            isEnabled = false
            fences = []
            return nil
        }
        if !isEnabled {
            isEnabled = true
            return reset(text)
        }
        let paragraph = text.paragraphRange(for: clamped(editedRange, in: text))
        let oldEnd = NSMaxRange(paragraph) - delta
        let first = fences.firstIndex { $0.location >= paragraph.location } ?? fences.endIndex
        let last = fences[first...].firstIndex { $0.location >= oldEnd } ?? fences.endIndex
        let removed = Array(fences[first..<last])
        let added = Self.fenceLines(in: text, range: paragraph)
        for index in last..<fences.endIndex { fences[index].location += delta }
        fences.replaceSubrange(first..<last, with: added)

        let fencesChanged = removed.count != added.count || !zip(removed, added).allSatisfy { $0.sameLine(as: $1) }
        return fencesChanged ? NSRange(location: paragraph.location, length: text.length - paragraph.location) : paragraph
    }

    /// Rebuilds the cache from scratch; returns the whole text's range.
    @discardableResult
    public mutating func reset(_ text: NSString) -> NSRange {
        let all = NSRange(location: 0, length: text.length)
        isEnabled = Self.isEnabled(forLength: text.length)
        fences = isEnabled ? Self.fenceLines(in: text, range: all) : []
        return all
    }

    /// The tokens for the whole lines covering `range`.
    public func tokens(in text: NSString, range: NSRange) -> [Token] {
        guard isEnabled else { return [] }
        let lines = text.lineRange(for: clamped(range, in: text))
        var open = openFence(before: lines.location)
        var tokens: [Token] = []
        var location = lines.location
        while location < NSMaxRange(lines) {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            defer { location = max(NSMaxRange(lineRange), location + 1) }
            var contentEnd = NSMaxRange(lineRange)
            while contentEnd > lineRange.location, Self.isNewline(text.character(at: contentEnd - 1)) { contentEnd -= 1 }
            let content = NSRange(location: lineRange.location, length: contentEnd - lineRange.location)
            if let fence = Self.fence(in: text, line: content) {
                let next = Self.apply(fence, to: open)
                // A fence-like line that neither opens nor closes is just code.
                tokens.append(Token(kind: open != nil && next != nil ? .codeBlock : .codeFence, range: content))
                open = next
            } else if open != nil {
                if content.length > 0 { tokens.append(Token(kind: .codeBlock, range: content)) }
            } else {
                Self.lineTokens(in: text, line: content, into: &tokens)
            }
        }
        return tokens
    }

    // MARK: - Fences

    private func openFence(before location: Int) -> Fence? {
        var open: Fence?
        for fence in fences {
            guard fence.location < location else { break }
            open = Self.apply(fence, to: open)
        }
        return open
    }

    /// The fence state after the fence line `fence`, given the state before it.
    private static func apply(_ fence: Fence, to open: Fence?) -> Fence? {
        guard let open else { return fence }
        let closes = fence.marker == open.marker && fence.count >= open.count && !fence.hasInfo
        return closes ? nil : open
    }

    private static func fenceLines(in text: NSString, range: NSRange) -> [Fence] {
        var result: [Fence] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            var end = NSMaxRange(lineRange)
            while end > lineRange.location, isNewline(text.character(at: end - 1)) { end -= 1 }
            if let fence = fence(in: text, line: NSRange(location: lineRange.location, length: end - lineRange.location)) {
                result.append(fence)
            }
            location = max(NSMaxRange(lineRange), location + 1)
        }
        return result
    }

    /// A fence line: up to 3 spaces, then 3+ backticks or tildes (a backtick fence's info string has no backtick).
    private static func fence(in text: NSString, line: NSRange) -> Fence? {
        var index = line.location
        let end = NSMaxRange(line)
        while index < end, index - line.location < 3, text.character(at: index) == space { index += 1 }
        guard index < end else { return nil }
        let marker = text.character(at: index)
        guard marker == backtick || marker == tilde else { return nil }
        let start = index
        while index < end, text.character(at: index) == marker { index += 1 }
        let count = index - start
        guard count >= 3 else { return nil }
        var hasInfo = false
        while index < end {
            let c = text.character(at: index)
            if marker == backtick, c == backtick { return nil }
            if c != space, c != tab { hasInfo = true }
            index += 1
        }
        return Fence(location: line.location, marker: marker, count: count, hasInfo: hasInfo)
    }

    // MARK: - Block-level tokens

    private static func lineTokens(in text: NSString, line: NSRange, into tokens: inout [Token]) {
        guard line.length > 0, line.length <= 10_000 else { return }
        let end = NSMaxRange(line)
        var index = line.location
        while index < end, index - line.location < 3, text.character(at: index) == space { index += 1 }
        guard index < end else { return }

        // Heading: 1–6 `#` followed by a space or the end of the line.
        var hashes = index
        while hashes < end, text.character(at: hashes) == hash { hashes += 1 }
        let level = hashes - index
        if (1...6).contains(level), hashes == end || isBlank(text.character(at: hashes)) {
            tokens.append(Token(kind: .heading(level: level), range: line))
            inlineTokens(in: text, range: NSRange(location: hashes, length: end - hashes), into: &tokens)
            return
        }

        // Block quote: the whole line, possibly nested (`> > `), then whatever follows as usual.
        if text.character(at: index) == greaterThan {
            tokens.append(Token(kind: .quote, range: line))
            var content = index
            while content < end, text.character(at: content) == greaterThan || isBlank(text.character(at: content)) {
                content += 1
            }
            inlineTokens(in: text, range: NSRange(location: content, length: end - content), into: &tokens)
            return
        }

        // List item: `-`/`*`/`+` or `1.`/`1)`, a space, and an optional task box.
        if let markerEnd = listMarkerEnd(in: text, from: index, end: end) {
            var markerRangeEnd = markerEnd
            if markerEnd + 3 <= end, text.character(at: markerEnd) == openBracket, text.character(at: markerEnd + 2) == closeBracket,
               [space, x, X].contains(text.character(at: markerEnd + 1)) {
                markerRangeEnd = markerEnd + 3
            }
            tokens.append(Token(kind: .listMarker, range: NSRange(location: index, length: markerRangeEnd - index)))
            inlineTokens(in: text, range: NSRange(location: markerRangeEnd, length: end - markerRangeEnd), into: &tokens)
            return
        }

        inlineTokens(in: text, range: NSRange(location: index, length: end - index), into: &tokens)
    }

    /// The index just past a list marker and its following space, or `nil`.
    private static func listMarkerEnd(in text: NSString, from start: Int, end: Int) -> Int? {
        let c = text.character(at: start)
        var index = start
        if c == dash || c == asterisk || c == plus {
            index += 1
        } else {
            while index < end, index - start < 9, isDigit(text.character(at: index)) { index += 1 }
            guard index > start, index < end, [dot, closeParen].contains(text.character(at: index)) else { return nil }
            index += 1
        }
        guard index == end || isBlank(text.character(at: index)) else { return nil }
        return min(index + 1, end)
    }

    // MARK: - Inline tokens

    private static func inlineTokens(in text: NSString, range: NSRange, into tokens: inout [Token]) {
        var index = range.location
        let end = NSMaxRange(range)
        while index < end {
            let c = text.character(at: index)
            if c == backslash {
                index += 2
                continue
            }
            if c == backtick {
                let run = runLength(of: backtick, in: text, at: index, end: end)
                if let close = findRun(of: backtick, length: run, in: text, from: index + run, end: end) {
                    tokens.append(Token(kind: .inlineCode, range: NSRange(location: index, length: close + run - index)))
                    index = close + run
                } else {
                    index += run
                }
                continue
            }
            if c == asterisk || c == underscore || c == tilde {
                let run = runLength(of: c, in: text, at: index, end: end)
                if let matched = emphasis(c, run: run, in: text, at: index, end: end, rangeStart: range.location, into: &tokens) {
                    index = matched
                } else {
                    index += run
                }
                continue
            }
            if c == openBracket || (c == bang && index + 1 < end && text.character(at: index + 1) == openBracket) {
                if let matched = link(in: text, at: index, end: end, into: &tokens) {
                    index = matched
                    continue
                }
            }
            if c == lessThan, let close = autolinkEnd(in: text, at: index, end: end) {
                tokens.append(Token(kind: .link, range: NSRange(location: index, length: close - index)))
                index = close
                continue
            }
            index += 1
        }
    }

    /// `**strong**`, `__strong__`, `*em*`, `_em_`, `~~del~~`. Returns the index after the closer if matched.
    private static func emphasis(
        _ marker: unichar, run: Int, in text: NSString, at index: Int, end: Int, rangeStart: Int, into tokens: inout [Token]
    ) -> Int? {
        let width: Int
        let kind: Kind
        if marker == tilde {
            guard run == 2 else { return nil }
            (width, kind) = (2, .strikethrough)
        } else {
            (width, kind) = run >= 2 ? (2, .strong) : (1, .emphasis)
        }
        let contentStart = index + width
        // An opener must be followed by a non-space; `_` must not sit inside a word (snake_case).
        guard contentStart < end, !isBlank(text.character(at: contentStart)) else { return nil }
        if marker == underscore, index > rangeStart, isWordCharacter(text.character(at: index - 1)) { return nil }

        var search = contentStart
        while let close = findRun(of: marker, length: width, in: text, from: search, end: end, exact: false) {
            let closerFollows = close + width < end ? text.character(at: close + width) : space
            if !isBlank(text.character(at: close - 1)),
               marker != underscore || !isWordCharacter(closerFollows) {
                tokens.append(Token(kind: kind, range: NSRange(location: index, length: close + width - index)))
                inlineTokens(in: text, range: NSRange(location: contentStart, length: close - contentStart), into: &tokens)
                return close + width
            }
            search = close + 1
        }
        return nil
    }

    /// `[text](url)` or `![alt](src)`. Returns the index after `)` if matched.
    private static func link(in text: NSString, at index: Int, end: Int, into tokens: inout [Token]) -> Int? {
        let open = text.character(at: index) == bang ? index + 1 : index
        var depth = 0
        var close = open
        while close < end {
            let c = text.character(at: close)
            if c == openBracket { depth += 1 }
            if c == closeBracket { depth -= 1; if depth == 0 { break } }
            close += 1
        }
        guard close < end, close + 1 < end, text.character(at: close + 1) == openParen else { return nil }
        var paren = close + 2
        while paren < end, text.character(at: paren) != closeParen { paren += 1 }
        guard paren < end else { return nil }
        tokens.append(Token(kind: .link, range: NSRange(location: index, length: close + 1 - index)))
        tokens.append(Token(kind: .linkTarget, range: NSRange(location: close + 1, length: paren + 1 - (close + 1))))
        inlineTokens(in: text, range: NSRange(location: open + 1, length: close - open - 1), into: &tokens)
        return paren + 1
    }

    /// `<scheme:…>` with no spaces. Returns the index after `>`.
    private static func autolinkEnd(in text: NSString, at index: Int, end: Int) -> Int? {
        var close = index + 1
        var sawColon = false
        while close < end {
            let c = text.character(at: close)
            if c == greaterThan { return sawColon && close > index + 3 ? close + 1 : nil }
            if isBlank(c) || c == lessThan { return nil }
            if c == colon { sawColon = true }
            close += 1
        }
        return nil
    }

    private static func runLength(of c: unichar, in text: NSString, at index: Int, end: Int) -> Int {
        var i = index
        while i < end, text.character(at: i) == c { i += 1 }
        return i - index
    }

    /// The start of the next run of `c` of exactly `length` (or at least `length` when `exact` is false).
    private static func findRun(of c: unichar, length: Int, in text: NSString, from start: Int, end: Int, exact: Bool = true) -> Int? {
        var i = start
        while i < end {
            guard text.character(at: i) == c else { i += 1; continue }
            let run = runLength(of: c, in: text, at: i, end: end)
            if exact ? run == length : run >= length { return i }
            i += run
        }
        return nil
    }

    private func clamped(_ range: NSRange, in text: NSString) -> NSRange {
        let location = min(max(range.location, 0), text.length)
        return NSRange(location: location, length: min(range.length, text.length - location))
    }

    // MARK: - Characters

    private static let space = unichar(0x20), tab = unichar(0x09), hash = unichar(0x23), greaterThan = unichar(0x3E),
        lessThan = unichar(0x3C), dash = unichar(0x2D), asterisk = unichar(0x2A), plus = unichar(0x2B),
        dot = unichar(0x2E), closeParen = unichar(0x29), openParen = unichar(0x28), openBracket = unichar(0x5B),
        closeBracket = unichar(0x5D), x = unichar(0x78), X = unichar(0x58), backtick = unichar(0x60),
        tilde = unichar(0x7E), underscore = unichar(0x5F), backslash = unichar(0x5C), bang = unichar(0x21),
        colon = unichar(0x3A)

    private static func isNewline(_ c: unichar) -> Bool { c == 0x0A || c == 0x0D || c == 0x2028 || c == 0x2029 }
    private static func isBlank(_ c: unichar) -> Bool { c == space || c == tab }
    private static func isDigit(_ c: unichar) -> Bool { (0x30...0x39).contains(c) }
    private static func isWordCharacter(_ c: unichar) -> Bool {
        isDigit(c) || (0x41...0x5A).contains(c) || (0x61...0x7A).contains(c) || c > 0x7F
    }
}
