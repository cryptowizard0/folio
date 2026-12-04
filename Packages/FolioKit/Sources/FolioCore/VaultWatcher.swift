import Foundation

/// Watches the whole Vault with an `NSFilePresenter` and reports what changed, coalesced: a burst of
/// events becomes one call to `onChange` once things have been quiet for `debounce`.
/// Hand the scope to `Vault.reconcile(_:unsavedEdits:)`.
///
/// Covers changes from other apps (Obsidian writes without coordination; reported about 1 s later, a `mv`
/// arrives as two plain changes) and from iCloud sync, including new conflict versions. Events that
/// happen while the app isn't running are never delivered: also run `reconcile(.everything)` at launch
/// and when the app becomes active.
///
/// The Vault's own writes come back as events too; they're harmless, because reconcile finds the
/// file's modification time already matches the index.
public final class VaultWatcher: Sendable {
    private let presenter: Presenter

    /// Starts watching immediately. Call `stop()` before dropping the watcher (switching Vaults).
    public init(root: URL, debounce: Duration = .milliseconds(300),
                onChange: @escaping @Sendable (ReconcileScope) -> Void) {
        presenter = Presenter(root: root, debounce: debounce, onChange: onChange)
        NSFileCoordinator.addFilePresenter(presenter)
    }

    public func stop() {
        NSFileCoordinator.removeFilePresenter(presenter)
        presenter.cancel()
    }
}

private final class Presenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    /// Root path spellings to strip from event URLs (temp folders may come back as /private/var/…).
    private let rootPaths: [String]
    private let debounce: Duration
    private let onChange: @Sendable (ReconcileScope) -> Void

    // Only touched on `queue`.
    private let queue = DispatchQueue(label: "folio.vault-watcher")
    private var pending: Set<String> = []
    private var everything = false
    private var flushItem: DispatchWorkItem?
    private var cancelled = false

    init(root: URL, debounce: Duration, onChange: @escaping @Sendable (ReconcileScope) -> Void) {
        presentedItemURL = root
        let spellings = [root.standardizedFileURL.path, root.resolvingSymlinksInPath().standardizedFileURL.path]
        rootPaths = Array(Set(spellings.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }))
        self.debounce = debounce
        self.onChange = onChange
        super.init()
    }

    func cancel() {
        queue.async { [self] in
            cancelled = true
            flushItem?.cancel()
        }
    }

    // MARK: NSFilePresenter

    func presentedSubitemDidChange(at url: URL) { record([url]) }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { record([oldURL, newURL]) }
    func presentedSubitemDidAppear(at url: URL) { record([url]) }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { record([url]) }

    func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
        record([url])
        completionHandler(nil)
    }

    func presentedItemDidChange() { recordEverything() }
    func presentedItemDidMove(to newURL: URL) { recordEverything() }

    // MARK: Coalescing

    private func record(_ urls: [URL]) {
        let paths = urls.map(relativePath(of:))
        queue.async { [self] in
            for path in paths {
                if let path { pending.insert(path) } else { everything = true }
            }
            scheduleFlush()
        }
    }

    private func recordEverything() {
        queue.async { [self] in
            everything = true
            scheduleFlush()
        }
    }

    private func scheduleFlush() {
        guard !cancelled else { return }
        flushItem?.cancel()
        let item = DispatchWorkItem { [self] in
            guard !cancelled, everything || !pending.isEmpty else { return }
            let scope: ReconcileScope = everything ? .everything : .paths(pending)
            pending = []
            everything = false
            onChange(scope)
        }
        flushItem = item
        let (seconds, attoseconds) = debounce.components
        let delay = Double(seconds) + Double(attoseconds) / 1e18
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// The Vault-relative path of `url`, `""` for the root, or `nil` if it can't be placed (→ reconcile everything).
    private func relativePath(of url: URL) -> String? {
        let candidates = [url.standardizedFileURL.path, url.resolvingSymlinksInPath().standardizedFileURL.path]
        for path in candidates {
            for root in rootPaths {
                if path == root { return "" }
                if path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
            }
        }
        return nil
    }
}
