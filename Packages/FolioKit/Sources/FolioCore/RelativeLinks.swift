import Foundation

/// The relative links in a Note's body: Markdown links and images (`[…](path)`, `![…](<path>)`) and HTML
/// `src`/`href` attributes. They are relative to the Note's folder, so they have to be re-pointed when Folio
/// moves the Note to a folder at another place (`../../../Attachments/a.png` from a sub-folder becomes
/// `../../Attachments/a.png` at the top of a Notebook).
enum RelativeLinks {
    /// `body` with every relative link that points inside the Vault re-pointed from `oldDirectory` to
    /// `newDirectory` (both Vault-relative), so it reaches the same file. URLs with a scheme, absolute paths,
    /// `#anchors`, links that climb out of the Vault and anything inside fenced code blocks are left alone.
    static func rebase(_ body: String, from oldDirectory: String, to newDirectory: String) -> String {
        guard oldDirectory != newDirectory else { return body }
        var inFence: Substring?
        let lines = body.components(separatedBy: "\n").map { line -> String in
            let trimmed = line.drop { $0 == " " }
            let marker = trimmed.prefix { $0 == "`" || $0 == "~" }
            if let fence = inFence {
                if marker.count >= fence.count, marker.first == fence.first { inFence = nil }
                return line
            }
            if marker.count >= 3, Set(marker).count == 1 {
                inFence = marker
                return line
            }
            return rebaseLine(line, from: oldDirectory, to: newDirectory)
        }
        return lines.joined(separator: "\n")
    }

    /// `path` relative to the directory `directory`; both Vault-relative.
    static func relativePath(to path: String, from directory: String) -> String {
        let target = path.split(separator: "/")
        let base = directory.split(separator: "/")
        let common = zip(target, base).prefix { $0 == $1 }.count
        let ups = Array(repeating: "..", count: base.count - common)
        return (ups + target.dropFirst(common).map(String.init)).joined(separator: "/")
    }

    // MARK: - Private

    private static var markdownLink: Regex<(Substring, Substring, Substring)> { /(\]\([ \t]*)(<[^>\n]*>|[^)\s<][^)\s]*)/ }
    private static var htmlAttribute: Regex<(Substring, Substring, Substring)> { /(\b(?:src|href)[ \t]*=[ \t]*)("[^"\n]*"|'[^'\n]*')/ }

    private static func rebaseLine(_ line: String, from old: String, to new: String) -> String {
        guard line.contains("](") || line.contains("src") || line.contains("href") else { return line }
        var result = line.replacing(markdownLink) { match in
            "\(match.output.1)\(rebaseDestination(String(match.output.2), from: old, to: new))"
        }
        result = result.replacing(htmlAttribute) { match in
            "\(match.output.1)\(rebaseDestination(String(match.output.2), from: old, to: new))"
        }
        return result
    }

    /// One link destination, possibly wrapped in `<…>` or quotes, possibly percent-encoded.
    private static func rebaseDestination(_ destination: String, from old: String, to new: String) -> String {
        for (open, close) in [("<", ">"), ("\"", "\""), ("'", "'")]
        where destination.count >= 2 && destination.hasPrefix(open) && destination.hasSuffix(close) {
            return open + rebasePath(String(destination.dropFirst().dropLast()), from: old, to: new) + close
        }
        return rebasePath(destination, from: old, to: new)
    }

    private static func rebasePath(_ link: String, from old: String, to new: String) -> String {
        guard !link.isEmpty, !link.hasPrefix("#"), !link.hasPrefix("/"),
              link.firstMatch(of: /^[A-Za-z][A-Za-z0-9+.\-]*:/) == nil
        else { return link }
        let split = link.firstIndex { $0 == "#" || $0 == "?" } ?? link.endIndex
        let raw = String(link[..<split])
        let decoded = raw.removingPercentEncoding ?? raw
        guard !decoded.isEmpty, let target = resolve(decoded, in: old) else { return link }
        var rebased = relativePath(to: target, from: new)
        if decoded != raw {
            rebased = rebased.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rebased
        }
        return rebased + link[split...]
    }

    /// The Vault-relative path `relative` points to from `directory`; `nil` if it climbs out of the Vault.
    private static func resolve(_ relative: String, in directory: String) -> String? {
        var components = directory.split(separator: "/").map(String.init)
        for component in relative.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..":
                guard !components.isEmpty else { return nil }
                components.removeLast()
            default: components.append(String(component))
            }
        }
        return components.joined(separator: "/")
    }
}
