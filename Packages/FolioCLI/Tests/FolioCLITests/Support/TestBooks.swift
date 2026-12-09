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
}

extension CLISandbox {
    /// Puts a PDF Book into `Books/` (as another device would sync it in) and returns its BookID, worked out
    /// from the GLOSSARY/spec definition: `<size in bytes>-<SHA-256 of the first 1 MB, hex>`.
    @discardableResult
    func addPDFBook(_ name: String, title: String? = nil, author: String? = nil, pages: Int = 3) throws -> String {
        let file = url("Books/\(name).pdf")
        try TestBooks.pdf(at: file, title: title, author: author, pages: pages)
        let data = try Data(contentsOf: file)
        let hash = SHA256.hash(data: data.prefix(1 << 20)).map { String(format: "%02x", $0) }.joined()
        return "\(data.count)-\(hash)"
    }

    /// Writes a Book state file `.folio/books/<id>.json` (Reading position, last read time, Finished),
    /// as Folio.app on another device would.
    func writeBookState(_ id: String, _ json: String) throws {
        try write(".folio/books/\(id).json", json)
    }
}
