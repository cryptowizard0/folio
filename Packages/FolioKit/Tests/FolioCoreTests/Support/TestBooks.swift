import CoreGraphics
import Foundation
import ZIPFoundation

/// Builds small PDF and EPUB files for Book tests, outside the Vault (like a file in ~/Downloads).
enum TestBooks {
    /// A PDF with `pages` pages and optional Title / Author document info.
    static func pdf(at url: URL, title: String? = nil, author: String? = nil, pages: Int = 3) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        var info: [CFString: Any] = [:]
        if let title { info[kCGPDFContextTitle] = title }
        if let author { info[kCGPDFContextAuthor] = author }
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for page in 0..<pages {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(red: Double(page % 3) / 2, green: 0.4, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: 20, y: 20, width: 160, height: 260))
            context.endPDFPage()
        }
        context.closePDF()
    }

    /// A minimal EPUB3 (OPF not at the root) with Dublin Core title and creator, and an optional cover image.
    static func epub(at url: URL, title: String, author: String?, cover: Data? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        let archive = try Archive(url: url, accessMode: .create)
        func add(_ path: String, _ data: Data, compressed: Bool = true) throws {
            try archive.addEntry(
                with: path, type: .file, uncompressedSize: Int64(data.count),
                compressionMethod: compressed ? .deflate : .none,
                provider: { position, size in data.subdata(in: Data.Index(position)..<Data.Index(position) + size) })
        }
        try add("mimetype", Data("application/epub+zip".utf8), compressed: false)
        try add("META-INF/container.xml", Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """.utf8))
        let creator = author.map { "<dc:creator>\($0)</dc:creator>" } ?? ""
        let coverItem = cover == nil ? "" :
            #"<item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>"#
        try add("OEBPS/content.opf", Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="uid">urn:uuid:\(UUID().uuidString)</dc:identifier>
                <dc:title>\(title)</dc:title>\(creator)<dc:language>zh-CN</dc:language>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                \(coverItem)
                <item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="c1"/></spine>
            </package>
            """.utf8))
        try add("OEBPS/nav.xhtml", Data("""
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
              <nav epub:type="toc"><ol><li><a href="text/ch1.xhtml">第一章</a></li></ol></nav></body></html>
            """.utf8))
        try add("OEBPS/text/ch1.xhtml", Data("""
            <html xmlns="http://www.w3.org/1999/xhtml"><body><p>\(title)</p></body></html>
            """.utf8))
        if let cover { try add("OEBPS/images/cover.png", cover) }
    }
}

extension TestVault {
    /// A folder outside the Vault to import Books from.
    var downloads: URL {
        root.deletingLastPathComponent().appending(path: "Downloads", directoryHint: .isDirectory)
    }
}
