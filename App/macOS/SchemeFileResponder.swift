import Foundation
import WebKit

/// What the app's `WKURLSchemeHandler`s (`folio-file://`, `folio-epub://`) share: mapping a URL path onto a file
/// inside a root folder without letting `..` escape it, and answering a task with the file's bytes read off the
/// main thread, unless WebKit stopped the task in the meantime.
@MainActor
final class SchemeFileResponder {
    private var stoppedTasks = Set<ObjectIdentifier>()

    /// The file at `path` below `root`; `nil` if there's no root or the path escapes it.
    static func file(at path: String, in root: URL?) -> URL? {
        guard let root = root?.standardizedFileURL else { return nil }
        let file = root.appending(path: path).standardizedFileURL
        let rootPath = root.path(percentEncoded: false)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return file.path(percentEncoded: false).hasPrefix(prefix) ? file : nil
    }

    /// Answers `task` with what `read` returns (run off the main thread; it may wait for iCloud), or fails it
    /// with "file does not exist" if `read` returns `nil`.
    func respond(to task: any WKURLSchemeTask, contentType: String, read: @escaping @Sendable () -> Data?) {
        guard let url = task.request.url else { return fail(task) }
        let id = ObjectIdentifier(task)
        Task {
            let data = await Task.detached(priority: .userInitiated, operation: read).value
            guard stoppedTasks.remove(id) == nil else { return }
            guard let data else { return fail(task) }
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": contentType, "Content-Length": String(data.count)])!
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }
    }

    func fail(_ task: any WKURLSchemeTask) {
        task.didFailWithError(URLError(.fileDoesNotExist))
    }

    /// Call from `webView(_:stop:)`: the task's answer, when it arrives, is dropped.
    func stop(_ task: any WKURLSchemeTask) {
        stoppedTasks.insert(ObjectIdentifier(task))
    }
}
