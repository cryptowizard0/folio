import Foundation
import NaturalLanguage

/// The words of a Note's text, as the term index (`NoteIndex+Terms.swift`) counts them: `NLTokenizer` word
/// segmentation, so Chinese splits into words (「架构」「复盘」) instead of characters or trigrams.
///
/// A term is a word of 2 to `maximumLength` characters, lower-cased; numbers are left out. Single characters
/// (「的」「了」, "a") are left out too: they carry almost no meaning on their own and would make the index far
/// bigger.
enum Terms {
    static let maximumLength = 32

    /// How many times each term occurs in `text`.
    static func counts(in text: String) -> [String: Int] {
        shared.withLock { tokenizer in
            var counts: [String: Int] = [:]
            tokenizer.string = text
            tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, attributes in
                guard !attributes.contains(.numeric) else { return true }
                let word = text[range]
                guard word.count >= 2, word.count <= maximumLength else { return true }
                counts[word.lowercased(), default: 0] += 1
                return true
            }
            return counts
        }
    }

    /// One tokenizer, reused: creating one per Note took about 1.6 s of indexing 10,000 Notes.
    private static let shared = LockedTokenizer()

    private final class LockedTokenizer: @unchecked Sendable { // `tokenizer` is only used inside `lock`
        private let lock = NSLock()
        private let tokenizer = NLTokenizer(unit: .word)

        func withLock<T>(_ body: (NLTokenizer) -> T) -> T {
            lock.withLock { body(tokenizer) }
        }
    }
}
