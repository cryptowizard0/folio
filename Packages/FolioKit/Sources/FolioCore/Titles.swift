import Foundation

/// Title rules (docs/MVP.md §3.1): Title = file name without `.md`; illegal characters become `-`;
/// a clash inside the same Notebook gets " 2", " 3", …; Untitled notes are named after the creation time.
enum Titles {
    static let untitledPrefix = "无标题"

    /// Characters that can't (or shouldn't, for iCloud/other platforms) appear in a file name.
    private static let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.newlines).union(.controlCharacters)
    /// Keep file names well under the 255-byte limit, leaving room for a suffix and `.md`.
    private static let maxUTF8Length = 200

    /// Cleans a user-typed title. Returns `nil` when nothing usable is left (keep the old title).
    static func sanitize(_ input: String) -> String? {
        var title = String(String.UnicodeScalarView(input.unicodeScalars.map { illegal.contains($0) ? "-" : $0 }))
        title = title.trimmingCharacters(in: .whitespaces)
        // A leading dot would make the Note a hidden file that every tool ignores.
        while title.hasPrefix(".") { title = "-" + title.dropFirst() }
        while title.utf8.count > maxUTF8Length { title.removeLast() }
        return title.isEmpty ? nil : title
    }

    static func untitled(at date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "\(untitledPrefix) \(formatter.string(from: date))"
    }

    /// `base`, or `base 2`, `base 3`, … — the first one not in `taken` (compared case-insensitively,
    /// as APFS and iCloud treat names).
    /// `excluding` is the Note's own current title when renaming, so it doesn't clash with itself.
    static func unique(_ base: String, taken: Set<String>, excluding: String? = nil) -> String {
        var takenKeys = Set(taken.map(key))
        if let excluding { takenKeys.remove(key(excluding)) }
        if !takenKeys.contains(key(base)) { return base }
        var n = 2
        while takenKeys.contains(key("\(base) \(n)")) { n += 1 }
        return "\(base) \(n)"
    }

    private static func key(_ title: String) -> String {
        title.precomposedStringWithCanonicalMapping.lowercased()
    }
}
