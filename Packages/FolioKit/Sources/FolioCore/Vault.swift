import CryptoKit
import Foundation

/// The one object the app uses to read and write a Vault: the only place that touches Vault files
/// and the index. Thread-safe and synchronous; file coordination can block (iCloud), so call it
/// off the main thread. Mutations are serialized internally.
///
/// Identity: Notes are identified by their Vault-relative path (`NoteID`); Notebooks by folder name.
///
/// Extending: add each capability as `extension Vault` in its own file (`Vault+Trash.swift`, …).
/// Mutations take `mutation.withLock`, write through `files` (coordinated, atomic) and keep the index
/// in step via `indexFile(at:text:)` / `index.remove(paths:)`; new index tables go in as new migrations
/// in `NoteIndex`. Read "now" only from `clock`.
public final class Vault: Sendable {
    public let root: URL
    let layout: VaultLayout
    let clock: VaultClock
    let files = CoordinatedFiles()
    let index: NoteIndex
    /// Serializes every operation that changes files or the index.
    let mutation = NSLock()

    private init(root: URL, index: NoteIndex, clock: VaultClock) {
        self.root = root.standardizedFileURL
        self.layout = VaultLayout(root: self.root)
        self.index = index
        self.clock = clock
    }

    /// Opens the folder at `root` as a Vault: creates the directory conventions (and Inbox) if needed and
    /// opens the index at `indexURL` as it was left last time. Lists are served from that index immediately;
    /// call `reconcile()` (in the background) to catch up with changes made while the app wasn't running.
    public static func open(at root: URL, indexURL: URL, clock: VaultClock = .system) throws -> Vault {
        let vault = Vault(root: root, index: try NoteIndex(url: indexURL), clock: clock)
        try vault.ensureLayout()
        return vault
    }

    /// Where the app keeps the index for the Vault at `root`: `Application Support/Folio/Index/<hash of the path>.sqlite`.
    /// One index per Vault folder, so switching Vaults never mixes them up. Local to this device; never synced.
    public static func defaultIndexURL(for root: URL) throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let key = SHA256.hash(data: Data(root.standardizedFileURL.path(percentEncoded: false).utf8))
            .prefix(8).map { String(format: "%02x", $0) }.joined()
        return support.appending(path: "Folio/Index/\(key).sqlite")
    }

    // MARK: - Notebooks

    /// All Notebooks: Inbox first (listed even if its folder is currently missing), the rest by name in pinyin order.
    public func notebooks() throws -> [Notebook] {
        let others = try visibleChildren(of: VaultLayout.notebooks, directories: true)
            .filter { $0 != VaultLayout.inboxName }
            .sorted(by: NameOrdering.areInIncreasingOrder)
        return [Notebook(name: VaultLayout.inboxName)] + others.map(Notebook.init(name:))
    }

    // MARK: - Notes

    /// The Notes in `scope`: Pinned Notes first, each group sorted by `order`.
    /// Served from the index (no Note file reads).
    public func notes(in scope: NoteScope, sortedBy order: NoteOrder = .modified) throws -> [Note] {
        try applyingPins(to: order.sort(index.notes(in: scope)))
    }

    /// Creates an empty Untitled note in the scope's Notebook; from All notes it goes into Inbox
    /// (which is re-created if it was deleted).
    public func createNote(in scope: NoteScope) throws -> Note {
        try mutation.withLock {
            let notebook: String
            switch scope {
            case .allNotes: notebook = VaultLayout.inboxName
            case .notebook(let name): notebook = name
            }
            let directory = layout.notebookPath(notebook)
            if notebook == VaultLayout.inboxName {
                try FileManager.default.createDirectory(at: layout.url(directory), withIntermediateDirectories: true)
            } else if !FileManager.default.fileExists(atPath: layout.url(directory).path) {
                throw VaultError.notebookNotFound(notebook)
            }
            let base = Titles.untitled(at: clock.now(), timeZone: clock.timeZone)
            let title = Titles.unique(base, taken: try titles(inNotebookOf: directory))
            let path = layout.notePath(directory: directory, title: title)
            try files.write(Data(), to: layout.url(path))
            return try indexFile(at: path, text: NoteText(""))
        }
    }

    /// The Note's body: the file's text without any front matter (front matter is never shown or written by Folio).
    public func body(of id: NoteID) throws -> String {
        try readText(id).body
    }

    /// Writes `body` to the Note's file (coordinated, atomic). Front matter currently on disk is kept verbatim
    /// in front of it. The Title is never derived from the body.
    @discardableResult
    public func save(_ body: String, to id: NoteID) throws -> Note {
        try mutation.withLock {
            let onDisk = try readText(id)
            let text = NoteText(frontMatter: onDisk.frontMatter, body: body)
            try files.write(Data(text.text.utf8), to: layout.url(id.path))
            return try withPin(indexFile(at: id.path, text: text))
        }
    }

    /// Renames the Note's file to `title` (the app calls this when the title field loses focus or on Return).
    /// Illegal characters become `-`; a clash in the same Notebook gets a number suffix; an empty title
    /// or the current title leaves the Note unchanged. The Note stays in its folder.
    @discardableResult
    public func rename(_ id: NoteID, to title: String) throws -> Note {
        try mutation.withLock {
            guard let current = NotePath(id.path), FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            guard let wanted = Titles.sanitize(title), wanted != current.title else {
                return try withPin(index.note(at: id.path) ?? indexFile(at: id.path, text: readText(id)))
            }
            let newTitle = Titles.unique(
                wanted, taken: try titles(inNotebookOf: current.directory), excluding: current.title)
            let newPath = layout.notePath(directory: current.directory, title: newTitle)
            try files.move(layout.url(id.path), to: layout.url(newPath))
            try index.remove(paths: [id.path])
            try movePins(from: id.path, to: newPath)
            return try withPin(indexFile(at: newPath, text: readText(NoteID(path: newPath))))
        }
    }

    // MARK: - Reconciliation

    /// Brings the index in line with the files on disk by comparing modification times, and reports what changed.
    /// Call it after `open` (in the background) and whenever the app becomes active.
    @discardableResult
    public func reconcile() throws -> [VaultChange] {
        try mutation.withLock {
            var indexed = try index.modificationTimes()
            var changes: [VaultChange] = []
            for path in noteFiles(under: VaultLayout.notebooks) {
                let known = indexed.removeValue(forKey: path)
                let modified = try files.modificationDate(layout.url(path)).timeIntervalSince1970
                guard known != modified else { continue }
                try indexFile(at: path, text: try readText(NoteID(path: path)))
                changes.append(known == nil ? .noteAdded(NoteID(path: path)) : .noteModified(NoteID(path: path)))
            }
            let removed = indexed.keys.sorted()
            try index.remove(paths: removed)
            changes += removed.map { .noteRemoved(NoteID(path: $0)) }
            return changes
        }
    }

    // MARK: - Index maintenance

    /// Reads the file's modification date and records `text` for it in the index.
    @discardableResult
    func indexFile(at path: String, text: NoteText) throws -> Note {
        guard let notePath = NotePath(path) else { throw VaultError.noteNotFound(NoteID(path: path)) }
        let modified = try files.modificationDate(layout.url(path))
        try index.upsert(IndexedNote(
            path: path,
            notebook: notePath.notebook,
            title: notePath.title,
            snippet: text.snippet,
            modified: modified.timeIntervalSince1970,
            body: text.body
        ))
        return Note(
            id: NoteID(path: path),
            title: notePath.title,
            notebook: notePath.notebook,
            subpath: notePath.subpath,
            snippet: text.snippet,
            modified: Date(timeIntervalSince1970: modified.timeIntervalSince1970)
        )
    }

    // MARK: - File system helpers

    func readText(_ id: NoteID) throws -> NoteText {
        let url = layout.url(id.path)
        guard NotePath(id.path) != nil, FileManager.default.fileExists(atPath: url.path) else {
            throw VaultError.noteNotFound(id)
        }
        return NoteText(String(decoding: try files.read(url), as: UTF8.self))
    }

    /// Titles already used in the Notebook that `directory` belongs to (including its sub-folders),
    /// or among the loose Notes directly under `Notebooks/`.
    func titles(inNotebookOf directory: String) throws -> Set<String> {
        let notebookDirectory: String
        if let notebook = NotePath(directory + "/x.md")?.notebook {
            notebookDirectory = layout.notebookPath(notebook)
        } else {
            return Set(try visibleChildren(of: VaultLayout.notebooks, directories: false)
                .compactMap { NotePath("\(VaultLayout.notebooks)/\($0)")?.title })
        }
        return Set(noteFiles(under: notebookDirectory).compactMap { NotePath($0)?.title })
    }

    /// Vault-relative paths of every visible `.md` file under `directory`, recursively.
    func noteFiles(under directory: String) -> [String] {
        // The path-based enumerator yields paths relative to `directory` (the URL-based one may
        // resolve symlinks such as /var → /private/var, which breaks relative paths).
        guard let enumerator = FileManager.default.enumerator(atPath: layout.url(directory).path) else { return [] }
        var paths: [String] = []
        while let relative = enumerator.nextObject() as? String {
            if (relative as NSString).lastPathComponent.hasPrefix(".") {
                enumerator.skipDescendants()
                continue
            }
            let path = "\(directory)/\(relative)"
            if NotePath(path) != nil, enumerator.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                paths.append(path)
            }
        }
        return paths
    }

    /// Names of the visible sub-directories (or files) directly inside `relativePath`; `[]` if it doesn't exist.
    private func visibleChildren(of relativePath: String, directories: Bool) throws -> [String] {
        let directory = layout.url(relativePath)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        return try urls
            .filter { try ($0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true) == directories }
            .map(\.lastPathComponent)
    }

    private func ensureLayout() throws {
        for directory in VaultLayout.directories + [layout.notebookPath(VaultLayout.inboxName)] {
            try FileManager.default.createDirectory(at: layout.url(directory), withIntermediateDirectories: true)
        }
    }
}
