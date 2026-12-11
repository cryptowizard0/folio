import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit
import FolioCore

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
    private let responder = SchemeFileResponder()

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
        let root: URL? = switch task.request.url?.host() {
        case Self.appHost: appRoot
        case Self.vaultHost: vaultRoot
        default: nil
        }
        guard let url = task.request.url,
              let file = SchemeFileResponder.file(at: url.path(percentEncoded: false), in: root)
        else { return responder.fail(task) }
        let type = UTType(filenameExtension: file.pathExtension)
        var contentType = type?.preferredMIMEType ?? "application/octet-stream"
        if type?.conforms(to: .text) == true { contentType += "; charset=utf-8" }
        responder.respond(to: task, contentType: contentType) { try? CoordinatedFiles().read(file) }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        responder.stop(task)
    }

    /// The navigation policy of a bundled page (the preview, the AI sidebar): it loads `page` itself and never
    /// navigates away. Web and mail links open in the default apps; everything else is ignored.
    static func policy(for action: WKNavigationAction, page: URL) -> WKNavigationActionPolicy {
        if action.navigationType == .other, action.targetFrame?.isMainFrame != false, action.request.url == page {
            return .allow
        }
        if action.navigationType == .linkActivated, let url = action.request.url,
           ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        return .cancel
    }
}
