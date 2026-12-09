import CoreGraphics
import CryptoKit
import Foundation

/// Small Book files for CLI tests.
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

    /// A minimal EPUB 3 with a Dublin Core title and optional creator, zipped with `/usr/bin/zip` (`mimetype`
    /// first and stored, as the format requires).
    static func epub(at url: URL, title: String, author: String? = nil) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appending(path: "epub-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: staging) }
        let creator = author.map { "<dc:creator>\($0)</dc:creator>" } ?? ""
        let files = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
                <?xml version="1.0" encoding="UTF-8"?>
                <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
                </container>
                """,
            "OEBPS/content.opf": """
                <?xml version="1.0" encoding="UTF-8"?>
                <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
                  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                    <dc:identifier id="uid">urn:uuid:\(UUID().uuidString)</dc:identifier>
                    <dc:title>\(title)</dc:title>\(creator)<dc:language>zh-CN</dc:language>
                  </metadata>
                  <manifest>
                    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                    <item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
                  </manifest>
                  <spine><itemref idref="c1"/></spine>
                </package>
                """,
            "OEBPS/nav.xhtml": """
                <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
                  <nav epub:type="toc"><ol><li><a href="ch1.xhtml">第一章</a></li></ol></nav></body></html>
                """,
            "OEBPS/ch1.xhtml": #"<html xmlns="http://www.w3.org/1999/xhtml"><body><p>\#(title)</p></body></html>"#,
        ]
        for (path, text) in files {
            let file = staging.appending(path: path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: url)
        try zip(["-X0q", url.path, "mimetype"], in: staging)
        try zip(["-X9qr", url.path, "META-INF", "OEBPS"], in: staging)
    }

    private static func zip(_ arguments: [String], in directory: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/zip")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// A Book file's BookID, worked out from the GLOSSARY/spec definition:
    /// `<size in bytes>-<SHA-256 of the first 1 MB, hex>`.
    static func bookID(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let hash = SHA256.hash(data: data.prefix(1 << 20)).map { String(format: "%02x", $0) }.joined()
        return "\(data.count)-\(hash)"
    }
}

extension CLISandbox {
    /// Puts a PDF Book into `Books/` (as another device would sync it in) and returns its BookID, worked out
    /// from the GLOSSARY/spec definition: `<size in bytes>-<SHA-256 of the first 1 MB, hex>`.
    @discardableResult
    func addPDFBook(_ name: String, title: String? = nil, author: String? = nil, pages: Int = 3) throws -> String {
        let file = url("Books/\(name).pdf")
        try TestBooks.pdf(at: file, title: title, author: author, pages: pages)
        return try TestBooks.bookID(of: file)
    }

    /// Writes a Book state file `.folio/books/<id>.json` (Reading position, last read time, Finished),
    /// as Folio.app on another device would.
    func writeBookState(_ id: String, _ json: String) throws {
        try write(".folio/books/\(id).json", json)
    }
}
