import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves the preview's files over `folio-file://`, so the web view never needs file-system access of its own:
/// - `folio-file://app/<file>`: the bundled preview page, CSS and scripts.
/// - `folio-file://vault/<path>`: files in the Vault, e.g. images a Note links to. The page's `<base>` is set to
///   the Note's folder, so relative links (`../../Attachments/x.png`) resolve the way they do on disk,
///   including images inserted by other tools.
/// Paths that escape their root (`..`) are refused.
@MainActor
final class FolioFileSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "folio-file"
    static let appHost = "app"
    static let vaultHost = "vault"

    var vaultRoot: URL?
    private let appRoot: URL?
    private var stoppedTasks = Set<ObjectIdentifier>()

    init(appRoot: URL?) {
        self.appRoot = appRoot
    }

    /// `folio-file://vault/<directory>/` for a Vault-relative directory (percent-encoded as needed).
    static func vaultURL(directory: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = vaultHost
        components.path = "/" + (directory.isEmpty ? "" : directory + "/")
        return components.url ?? URL(string: "\(scheme)://\(vaultHost)/")!
    }

    static let pageURL = URL(string: "\(scheme)://\(appHost)/preview.html")!

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let file = resolve(url) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let id = ObjectIdentifier(task)
        Task {
            // Coordinated read off the main thread: it may wait for iCloud to download the file.
            let data = await Task.detached(priority: .userInitiated) { Self.read(file) }.value
            guard stoppedTasks.remove(id) == nil else { return }
            guard let data else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let type = UTType(filenameExtension: file.pathExtension)
            var contentType = type?.preferredMIMEType ?? "application/octet-stream"
            if type?.conforms(to: .text) == true { contentType += "; charset=utf-8" }
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": contentType, "Content-Length": String(data.count)])!
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        stoppedTasks.insert(ObjectIdentifier(task))
    }

    private func resolve(_ url: URL) -> URL? {
        let root: URL? = switch url.host() {
        case Self.appHost: appRoot
        case Self.vaultHost: vaultRoot
        default: nil
        }
        guard let root = root?.standardizedFileURL else { return nil }
        let file = root.appending(path: url.path(percentEncoded: false)).standardizedFileURL
        let rootPath = root.path(percentEncoded: false)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return file.path(percentEncoded: false).hasPrefix(prefix) ? file : nil
    }

    nonisolated private static func read(_ url: URL) -> Data? {
        var result: Data?
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { url in
            result = try? Data(contentsOf: url)
        }
        return result
    }
}
