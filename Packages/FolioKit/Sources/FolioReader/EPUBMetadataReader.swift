import Foundation
import ZIPFoundation

/// MINIMAL EPUB reader for Book import (ticket #6): container.xml → OPF → first `dc:title`, first `dc:creator`
/// and the cover image. Ticket #7 replaces this with the full package parser (spine, manifest, TOC) and should
/// make `BookMetadata.read(from:format:)` take its metadata from there, then delete this file.
enum EPUBMetadataReader {
    enum Failure: Error {
        case missingEntry(String)
        case noRootfile
    }

    static func read(from url: URL) throws -> BookMetadata {
        let archive = try Archive(url: url, accessMode: .read)
        let container = try entry("META-INF/container.xml", in: archive)
        guard let opfPath = ContainerParser.rootfilePath(container) else { throw Failure.noRootfile }
        let opf = OPFParser(try entry(opfPath, in: archive))

        var metadata = BookMetadata(title: opf.title, author: opf.creator)
        if let href = opf.coverHref {
            let coverPath = resolve(href, relativeTo: opfPath)
            if let cover = try? entry(coverPath, in: archive) {
                metadata.cover = cover
                let ext = (coverPath as NSString).pathExtension.lowercased()
                metadata.coverExtension = ext.isEmpty ? "img" : ext
            }
        }
        return metadata
    }

    private static func entry(_ path: String, in archive: Archive) throws -> Data {
        guard let entry = archive[path] else { throw Failure.missingEntry(path) }
        var data = Data()
        _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
        return data
    }

    /// Resolves a percent-encoded `href` (fragment dropped) against the directory of the file at `base`.
    static func resolve(_ href: String, relativeTo base: String) -> String {
        let path = (href.split(separator: "#", maxSplits: 1).first.map(String.init) ?? href)
        let decoded = path.removingPercentEncoding ?? path
        var components = (base as NSString).deletingLastPathComponent.split(separator: "/").map(String.init)
        for part in decoded.split(separator: "/").map(String.init) {
            switch part {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(part)
            }
        }
        return components.joined(separator: "/")
    }
}

/// `META-INF/container.xml`: the first `rootfile`'s `full-path`.
private final class ContainerParser: NSObject, XMLParserDelegate {
    private var path: String?

    static func rootfilePath(_ data: Data) -> String? {
        let delegate = ContainerParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        parser.parse()
        return delegate.path
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        if elementName == "rootfile", path == nil, let fullPath = attributes["full-path"], !fullPath.isEmpty {
            path = fullPath
        }
    }
}

/// The OPF bits import needs. Elements are matched by local name (namespaces processed).
private final class OPFParser: NSObject, XMLParserDelegate {
    private(set) var title: String?
    private(set) var creator: String?
    private var coverImageHref: String?       // EPUB3: manifest item with properties~="cover-image"
    private var coverMetaID: String?          // EPUB2: <meta name="cover" content="<id>"/>
    private var items: [(id: String, href: String, mediaType: String)] = []
    private var text: String?
    private var inMetadata = false

    init(_ data: Data) {
        super.init()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = self
        parser.parse()
    }

    /// Cover fallbacks, in order: EPUB3 cover-image → EPUB2 meta cover → an image item whose id/href says "cover".
    var coverHref: String? {
        if let coverImageHref { return coverImageHref }
        if let coverMetaID, let item = items.first(where: { $0.id == coverMetaID }) { return item.href }
        return items.first { $0.mediaType.hasPrefix("image/")
            && ($0.id.lowercased().contains("cover") || $0.href.lowercased().contains("cover")) }?.href
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        switch elementName {
        case "metadata": inMetadata = true
        case "title" where inMetadata && title == nil, "creator" where inMetadata && creator == nil: text = ""
        case "meta" where attributes["name"] == "cover": coverMetaID = attributes["content"]
        case "item":
            guard let id = attributes["id"], let href = attributes["href"] else { return }
            let mediaType = attributes["media-type"] ?? ""
            items.append((id, href, mediaType))
            let properties = (attributes["properties"] ?? "").split(separator: " ")
            if properties.contains("cover-image"), coverImageHref == nil { coverImageHref = href }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text?.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        switch elementName {
        case "metadata": inMetadata = false
        case "title", "creator":
            guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            text = nil
            guard !value.isEmpty else { return }
            if elementName == "title" { title = value } else { creator = value }
        default: break
        }
    }
}
