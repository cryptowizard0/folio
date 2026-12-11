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
    let downloads: ICloudDownloads
    let files = CoordinatedFiles()
    let index: NoteIndex
    /// Serializes every operation that changes files or the index.
    let mutation = NSLock()

    private init(root: URL, index: NoteIndex, clock: VaultClock, downloads: ICloudDownloads) {
        self.root = root.standardizedFileURL
        self.layout = VaultLayout(root: self.root)
        self.index = index
        self.clock = clock
        self.downloads = downloads
    }

    /// Opens the folder at `root` as a Vault: creates the directory conventions (and Inbox) if needed and
    /// opens the index at `indexURL` as it was left last time. Lists are served from that index immediately;
    /// call `reconcile(checkForChanges())` (in the background) to catch up with changes made while the app wasn't
    /// running. Throws `.vaultMissing` if there's no folder at `root`.
    ///
    /// - Parameter indexesTerms: whether the index also keeps the term index that `relatedNotes(to:limit:)` needs
    ///   (the CLI's index only, ADR-0002). Always open one index file the same way.
    public static func open(
        at root: URL, indexURL: URL, clock: VaultClock = .system, downloads: ICloudDownloads = .system,
        indexesTerms: Bool = false
    ) throws -> Vault {
        let index = try NoteIndex(url: indexURL, indexesTerms: indexesTerms)
        let vault = Vault(root: root, index: index, clock: clock, downloads: downloads)
        guard vault.isDirectory("") else { throw VaultError.vaultMissing }
        try vault.ensureLayout()
        return vault
    }

    /// Opens a folder that already is a Vault, without creating anything in it (the CLI's entry point; only
    /// `folio init` uses `open`, which sets up a new Vault). The folder must have a `Notebooks/` directory;
    /// missing Inbox, `Attachments/` etc. are left missing (Inbox is re-created when a Note is created in it).
    /// Throws `.vaultMissing` — before touching the index — if there's no `Notebooks/` at `root`.
    /// `indexesTerms` as for `open`.
    public static func openExisting(
        at root: URL, indexURL: URL, clock: VaultClock = .system, downloads: ICloudDownloads = .system,
        indexesTerms: Bool = false
    ) throws -> Vault {
        guard isVault(at: root) else { throw VaultError.vaultMissing }
        let index = try NoteIndex(url: indexURL, indexesTerms: indexesTerms)
        return Vault(root: root, index: index, clock: clock, downloads: downloads)
    }

    /// Whether the folder at `root` is a Vault: it has a `Notebooks/` folder (what `openExisting` requires).
    public static func isVault(at root: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let notebooks = VaultLayout(root: root.standardizedFileURL).url(VaultLayout.notebooks)
        return FileManager.default.fileExists(atPath: notebooks.path, isDirectory: &isDirectory) && isDirectory.boolValue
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

    /// The Notes in `scope`: Pinned Notes first, each group sorted by `order`. With `tags`, only the Notes whose
    /// front matter has every one of them (compared case-insensitively). With `modified`, only the Notes whose
    /// modification time lies in that range.
    /// Served from the index (no Note file reads).
    public func notes(
        in scope: NoteScope, sortedBy order: NoteOrder = .modified, taggedWith tags: Set<String> = [],
        modified range: ModifiedRange = .any
    ) throws -> [Note] {
        var notes = try index.notes(in: scope)
        if range != .any { notes = notes.filter { range.contains($0.modified) } }
        if !tags.isEmpty {
            let wanted = Set(tags.map { $0.lowercased() })
            notes = notes.filter { wanted.isSubset(of: Set($0.tags.map { $0.lowercased() })) }
        }
        return try applyingPins(to: order.sort(notes))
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
            let directory = try existingNotebookDirectory(notebook)
            let path = try createNoteFile(in: directory, title: Titles.untitled(clock), data: Data())
            return try indexFile(at: path, text: NoteText(""))
        }
    }

    /// Writes `data` as a new Note file titled `title` in `directory` (a number suffix on a clash with a Title in
    /// its Notebook) and returns its path. Call inside `mutation`.
    func createNoteFile(in directory: String, title: String, data: Data) throws -> String {
        try placingUniquely {
            let path = layout.notePath(directory: directory, title: Titles.unique(title, taken: try titles(inNotebookOf: directory)))
            try files.create(data, at: layout.url(path))
            return path
        }
    }

    /// Runs `place` — which picks a free name and puts a file or folder there without replacing anything
    /// (`CoordinatedFiles.create` / `move` / `copy`) — again whenever the name it picked was taken in the meantime
    /// (by another process: Folio.app, a parallel `folio` run), so it picks the next free one. Call inside `mutation`.
    func placingUniquely<T>(_ place: () throws -> T) throws -> T {
        for _ in 0..<100 {
            do {
                return try place()
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        return try place()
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
            try keepUnreconciledExternalEdit(onDisk, of: id, about: body)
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
            let newPath = try placingUniquely {
                let newTitle = Titles.unique(
                    wanted, taken: try titles(inNotebookOf: current.directory), excluding: current.title)
                let newPath = layout.notePath(directory: current.directory, title: newTitle)
                try files.move(layout.url(id.path), to: layout.url(newPath))
                return newPath
            }
            try index.remove(paths: [id.path])
            try movePins(from: id.path, to: newPath)
            return try withPin(indexFile(at: newPath, text: readText(NoteID(path: newPath))))
        }
    }

    // MARK: - Reconciliation

    /// Brings the index in line with the files on disk by comparing modification times, and reports what changed.
    /// Same as `reconcile(.everything)`; see `Vault+Reconcile.swift`. After `open` and whenever the app becomes
    /// active, prefer `reconcile(checkForChanges())`, which doesn't hold up other calls while it looks at every file.
    @discardableResult
    public func reconcile() throws -> [VaultChange] {
        try reconcile(.everything)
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
            body: text.body,
            tags: text.tags
        ))
        return Note(
            id: NoteID(path: path),
            title: notePath.title,
            notebook: notePath.notebook,
            subpath: notePath.subpath,
            snippet: text.snippet,
            modified: Date(timeIntervalSince1970: modified.timeIntervalSince1970),
            tags: text.tags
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
        guard let notebook = NotePath.notebook(ofDirectory: directory) else {
            return Set(try visibleChildren(of: VaultLayout.notebooks, directories: false)
                .compactMap { NotePath("\(VaultLayout.notebooks)/\($0)")?.title })
        }
        return Set(noteFiles(under: layout.notebookPath(notebook)).compactMap { NotePath($0)?.title })
    }

    /// Vault-relative paths of every visible `.md` file under `directory`, recursively.
    func noteFiles(under directory: String) -> [String] {
        // The path-based enumerator yields paths relative to `directory` (the URL-based one may
        // resolve symlinks such as /var → /private/var, which breaks relative paths).
        guard let enumerator = FileManager.default.enumerator(atPath: layout.url(directory).path) else { return [] }
        var paths: [String] = []
        // One autorelease pool per entry: the enumerator's strings and attribute dictionaries would otherwise
        // pile up until the caller's pool drains (~1 KB per file).
        var done = false
        while !done {
            autoreleasepool {
                guard let relative = enumerator.nextObject() as? String else {
                    done = true
                    return
                }
                if (relative as NSString).lastPathComponent.hasPrefix(".") {
                    enumerator.skipDescendants()
                    return
                }
                let path = "\(directory)/\(relative)"
                if NotePath(path) != nil, enumerator.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                    paths.append(path)
                }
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
        for directory in VaultLayout.directories + [layout.notebookPath(VaultLayout.inboxName)] where !isDirectory(directory) {
            try files.createDirectory(layout.url(directory))
        }
    }

    /// Throws `.vaultMissing` if the Vault folder or its `Notebooks/` is gone, so nothing re-creates the Vault's
    /// folders at its old place and reconcile doesn't mistake it for every Note being deleted.
    func ensureVaultIsPresent() throws {
        guard isDirectory(VaultLayout.notebooks) else { throw VaultError.vaultMissing }
    }
}
