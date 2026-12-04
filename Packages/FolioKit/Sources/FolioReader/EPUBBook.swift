import Foundation
import ZIPFoundation

/// An EPUB's package, parsed: `META-INF/container.xml` → the OPF package document → reading order (spine),
/// resources (manifest), metadata and cover.
///
/// Every path is relative to the root of the EPUB archive (= the unpacked folder), with `/` separators, no
/// percent-encoding and no `#fragment`: `OEBPS/text/chapter 1.xhtml`.
public struct EPUBBook: Hashable, Sendable {
    /// Dublin Core metadata from the package document.
    public struct Metadata: Hashable, Sendable {
        /// The first `dc:title`.
        public var title: String?
        /// Every `dc:creator`, in order.
        public var authors: [String]
        public var language: String?
        /// The package's unique identifier (`dc:identifier` named by `unique-identifier`).
        public var identifier: String?

        public init(title: String? = nil, authors: [String] = [], language: String? = nil, identifier: String? = nil) {
            self.title = title
            self.authors = authors
            self.language = language
            self.identifier = identifier
        }
    }

    /// One resource in the manifest.
    public struct ManifestItem: Hashable, Sendable {
        public var id: String
        public var path: String
        public var mediaType: String
        /// EPUB3 `properties`, e.g. `nav`, `cover-image`.
        public var properties: [String]
    }

    /// One item in reading order. The Reading position's `spine` is an index into `EPUBBook.spine`.
    public struct SpineItem: Hashable, Sendable {
        public var path: String
        public var mediaType: String
        /// `false` for `linear="no"` (notes, pop-ups…). Folio still keeps them in reading order.
        public var isLinear: Bool
    }

    /// One table-of-contents entry, with its sub-entries.
    public struct TOCEntry: Hashable, Sendable {
        public var title: String
        /// The file it points to; `nil` for a heading that links nowhere.
        public var path: String?
        public var fragment: String?
        /// Which spine item `path` is, if it's in the spine.
        public var spineIndex: Int?
        public var children: [TOCEntry]

        public init(title: String, path: String?, fragment: String?, spineIndex: Int?, children: [TOCEntry] = []) {
            self.title = title
            self.path = path
            self.fragment = fragment
            self.spineIndex = spineIndex
            self.children = children
        }
    }

    public enum Failure: Error, Hashable {
        /// A file the package needs is missing from the archive.
        case missingFile(String)
        /// A file is not well-formed XML.
        case malformed(String)
        /// `container.xml` names no package document.
        case noPackageDocument
    }

    /// Where the OPF package document is, e.g. `OEBPS/content.opf`.
    public var packagePath: String
    public var metadata: Metadata
    public var manifest: [ManifestItem]
    /// Reading order. Itemrefs that name no manifest item are left out.
    public var spine: [SpineItem]
    /// The table of contents: EPUB3's nav document if there is one, else EPUB2's NCX. Empty if neither.
    public var toc: [TOCEntry]
    /// The cover image's path, if the package names one.
    public var coverPath: String?

    /// Parses an EPUB from its files. Pure: `file` returns the contents of the file at an archive path, or `nil`
    /// if there is no such file.
    public init(reading file: (String) throws -> Data?) throws {
        func xml(_ path: String) throws -> XMLTree {
            guard let data = try file(path) else { throw Failure.missingFile(path) }
            guard let tree = XMLTree.parse(data) else { throw Failure.malformed(path) }
            return tree
        }

        let container = try xml("META-INF/container.xml")
        guard let packagePath = container.first(named: "rootfile", where: { ($0["full-path"] ?? "").isEmpty == false })?["full-path"]
        else { throw Failure.noPackageDocument }
        self.packagePath = packagePath

        let package = try xml(packagePath)
        let dc = package.child(named: "metadata")?.children ?? []
        let identifiers = dc.filter { $0.name == "identifier" }
        metadata = Metadata(
            title: dc.first { $0.name == "title" && $0.trimmedText != nil }?.trimmedText,
            authors: dc.filter { $0.name == "creator" }.compactMap(\.trimmedText),
            language: dc.first { $0.name == "language" }?.trimmedText,
            identifier: (identifiers.first { $0["id"] != nil && $0["id"] == package["unique-identifier"] }
                         ?? identifiers.first)?.trimmedText)
        manifest = package.child(named: "manifest")?.children(named: "item").compactMap { item in
            guard let id = item["id"], let href = item["href"] else { return nil }
            return ManifestItem(
                id: id, path: Self.resolve(href, relativeTo: packagePath).path,
                mediaType: item["media-type"] ?? "",
                properties: (item["properties"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
        } ?? []
        let byID = Dictionary(manifest.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Cover, in order: EPUB3 cover-image → EPUB2 <meta name="cover" content="<id>"> → an image whose id or
        // path says "cover".
        let coverMetaID = dc.first { $0.name == "meta" && $0["name"] == "cover" }?["content"]
        let images = manifest.filter { $0.mediaType.hasPrefix("image/") }
        coverPath = (images.first { $0.properties.contains("cover-image") }
            ?? images.first { $0.id == coverMetaID }
            ?? images.first { $0.id.lowercased().contains("cover") || $0.path.lowercased().contains("cover") })?.path

        let spineElement = package.child(named: "spine")
        spine = spineElement?.children(named: "itemref").compactMap { ref in
            guard let id = ref["idref"], let item = byID[id] else { return nil }
            return SpineItem(path: item.path, mediaType: item.mediaType, isLinear: ref["linear"] != "no")
        } ?? []

        toc = []
        let spineIndexByPath = Dictionary(spine.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
        let entry: MakeEntry = { title, href, file, children in
            let target = href.map { Self.resolve($0, relativeTo: file) }
            guard let title, target != nil || !children.isEmpty else { return nil }
            return TOCEntry(title: title, path: target?.path, fragment: target?.fragment,
                            spineIndex: target.flatMap { spineIndexByPath[$0.path] }, children: children)
        }
        if let nav = manifest.first(where: { $0.properties.contains("nav") }),
           let tree = try? file(nav.path).flatMap(XMLTree.parse) {
            toc = Self.navEntries(tree, file: nav.path, entry: entry)
        }
        if toc.isEmpty {
            let ncx = spineElement?["toc"].flatMap { byID[$0] }
                ?? manifest.first { $0.mediaType == "application/x-dtbncx+xml" }
            if let ncx, let tree = try? file(ncx.path).flatMap(XMLTree.parse) {
                toc = Self.ncxEntries(tree, file: ncx.path, entry: entry)
            }
        }
    }

    /// The spine index of the file at `path` (an archive path), if it is in the spine.
    public func spineIndex(of path: String) -> Int? {
        spine.firstIndex { $0.path == path }
    }

    private typealias MakeEntry = (_ title: String?, _ href: String?, _ file: String, _ children: [TOCEntry]) -> TOCEntry?

    /// EPUB3 nav document: `<nav epub:type="toc"><ol><li><a href>…</a><ol>…</ol></li></ol></nav>`.
    private static func navEntries(_ tree: XMLTree, file: String, entry: MakeEntry) -> [TOCEntry] {
        let navs = tree.all(named: "nav")
        let isTOC = { (nav: XMLTree) in (nav["type"] ?? "").split(separator: " ").contains("toc") }
        guard let nav = navs.first(where: isTOC) ?? navs.first, let list = nav.first(named: "ol") else { return [] }
        func items(_ list: XMLTree) -> [TOCEntry] {
            list.children(named: "li").compactMap { li in
                let label = li.child(named: "a") ?? li.child(named: "span")
                let children = li.child(named: "ol").map(items) ?? []
                return entry(label?.trimmedText, label?["href"], file, children)
            }
        }
        return items(list)
    }

    /// EPUB2 NCX: `<navMap><navPoint><navLabel><text>…</text></navLabel><content src/>…</navPoint></navMap>`.
    private static func ncxEntries(_ tree: XMLTree, file: String, entry: MakeEntry) -> [TOCEntry] {
        guard let navMap = tree.first(named: "navMap") else { return [] }
        func points(_ parent: XMLTree) -> [TOCEntry] {
            parent.children(named: "navPoint").compactMap { point in
                entry(point.child(named: "navLabel")?.trimmedText, point.child(named: "content")?["src"], file,
                      points(point))
            }
        }
        return points(navMap)
    }

    /// Parses the EPUB file at `url` (reads the archive; doesn't unpack it).
    public static func open(_ url: URL) throws -> EPUBBook {
        try EPUBBook(reading: try archiveReader(url))
    }

    /// Parses an EPUB already unpacked into `directory` (see `unpack(_:into:)`).
    public static func open(unpackedAt directory: URL) throws -> EPUBBook {
        try EPUBBook { path in
            let file = directory.appending(path: path)
            return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? try Data(contentsOf: file) : nil
        }
    }

    /// Extracts every file of the EPUB at `url` into `directory` (created if needed), keeping archive paths.
    /// Entries that would land outside `directory` are refused.
    public static func unpack(_ url: URL, into directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.unzipItem(at: url, to: directory, skipCRC32: true)
    }

    /// Title, authors and cover for the Bookshelf.
    static func bookMetadata(from url: URL) throws -> BookMetadata {
        let read = try archiveReader(url)
        let book = try EPUBBook(reading: read)
        let separator = (book.metadata.language ?? "").lowercased().hasPrefix("zh") ? "、" : ", "
        var metadata = BookMetadata(
            title: book.metadata.title,
            author: book.metadata.authors.isEmpty ? nil : book.metadata.authors.joined(separator: separator))
        if let coverPath = book.coverPath, let cover = try? read(coverPath) {
            metadata.cover = cover
            let ext = (coverPath as NSString).pathExtension.lowercased()
            metadata.coverExtension = ext.isEmpty ? "img" : ext
        }
        return metadata
    }

    private static func archiveReader(_ url: URL) throws -> (String) throws -> Data? {
        let archive = try Archive(url: url, accessMode: .read)
        return { path in
            guard let entry = archive[path] else { return nil }
            var data = Data()
            _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
            return data
        }
    }

    /// Resolves an `href` found in the file at `base` (both archive paths) to an archive path and a fragment.
    /// The href is percent-decoded; `.` and `..` are applied.
    static func resolve(_ href: String, relativeTo base: String) -> (path: String, fragment: String?) {
        let parts = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = parts.first.map(String.init) ?? ""
        let fragment = parts.count > 1 ? (String(parts[1]).removingPercentEncoding ?? String(parts[1])) : nil
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        guard !decoded.isEmpty else { return (base, fragment) }
        var components = decoded.hasPrefix("/") ? [] :
            (base as NSString).deletingLastPathComponent.split(separator: "/").map(String.init)
        for part in decoded.split(separator: "/").map(String.init) {
            switch part {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(part)
            }
        }
        return (components.joined(separator: "/"), fragment.flatMap { $0.isEmpty ? nil : $0 })
    }
}
