import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves an unpacked EPUB (chapters, CSS, images, fonts) over `folio-epub://book/<archive path>`, so the reader's
/// web view needs no file access of its own and relative links inside the book resolve as they do in the archive.
/// Content types come from the book's manifest, so XHTML chapters are parsed as XHTML. Paths that escape the book's
/// folder (`..`) are refused.
@MainActor
final class EPUBSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "folio-epub"
    static let host = "book"

    /// The unpacked book; `nil` until it's ready.
    var root: URL?
    /// Archive path → media type, from the manifest.
    var mediaTypes: [String: String] = [:]
    private let responder = SchemeFileResponder()

    /// `folio-epub://book/<path>` with an optional fragment and query items.
    static func url(path: String, fragment: String? = nil, query: [URLQueryItem] = []) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/" + path
        components.fragment = fragment
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }

    /// The archive path a `folio-epub://book/…` URL points to.
    static func path(of url: URL) -> String? {
        guard url.scheme == scheme, url.host() == host else { return nil }
        return String(url.path(percentEncoded: false).drop { $0 == "/" })
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        // The unpacked copy is this device's cache, not a Vault file: read it directly.
        guard let url = task.request.url, let path = Self.path(of: url),
              let file = SchemeFileResponder.file(at: path, in: root)
        else { return responder.fail(task) }
        responder.respond(to: task, contentType: contentType(of: path)) { try? Data(contentsOf: file) }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        responder.stop(task)
    }

    private func contentType(of path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        if let type = mediaTypes[path], !type.isEmpty { return type }
        if ext == "xhtml" || ext == "xht" { return "application/xhtml+xml" }
        let type = UTType(filenameExtension: ext)
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        return ext == "css" || ext == "js" ? mime + "; charset=utf-8" : mime
    }
}
