import Foundation
import FolioReader

/// The Bookshelf (ticket #6): importing EPUB and PDF files into `Books/`, Currently reading, Finished, and the
/// Reading position.
///
/// - A Book is identified by its content (`BookID`: size + SHA-256 of the first 1 MB), so renaming the file
///   (in Finder, or on another device) keeps its state.
/// - Its synced state (Reading position, last read time, Finished) is one file per Book,
///   `.folio/books/<bookId>.json`, so two devices reading different Books never write the same file.
/// - Covers are cached on this device only, next to the index.
/// - Books that appear, disappear or get renamed outside Folio, and state files arriving from other devices,
///   are picked up by `reconcile` (any scope touching `Books/` or `.folio/books/`).
extension Vault {
    static let bookStateDirectory = "\(VaultLayout.folio)/books"

    // MARK: - Importing

    /// Copies an EPUB or PDF into `Books/` (the original stays where it is). If a Book with the same content is
    /// already in the Vault, nothing is copied and `.alreadyOnShelf` is returned ("已在书架").
    /// A name clash in `Books/` gets a number suffix. Title, author and cover come from the file's metadata.
    public func importBook(from source: URL) throws -> BookImport {
        guard let format = BookFormat(pathExtension: source.pathExtension) else {
            throw BookError.unsupportedFormat(source.pathExtension)
        }
        let id = try files.reading(source) { try BookID.of(fileAt: $0) }
        return try mutation.withLock {
            try reconcileBooks() // a copy may have synced in from another device since the last reconcile
            if let existing = try index.indexedBook(id) { return .alreadyOnShelf(existing.book) }
            let path = try uniqueBookPath(named: source.deletingPathExtension().lastPathComponent,
                                          extension: source.pathExtension)
            try files.copy(source, to: layout.url(path))
            return .added(try indexBook(at: path, id: id, format: format).book)
        }
    }

    // MARK: - Listing

    /// Every Book, by title (Chinese in pinyin order). Served from the index.
    public func books() throws -> [Book] {
        try index.indexedBooks().map(\.book).sorted {
            $0.title == $1.title ? $0.path < $1.path : NameOrdering.areInIncreasingOrder($0.title, $1.title)
        }
    }

    /// Books opened at least once (on any device) and not marked Finished, most recently read first.
    public func currentlyReading() throws -> [Book] {
        try index.currentlyReadingBooks()
    }

    public func book(_ id: BookID) throws -> Book {
        guard let row = try index.indexedBook(id) else { throw BookError.bookNotFound(id) }
        return row.book
    }

    /// The Book file to hand to the reader (PDFKit, or the EPUB unpacker). Check `downloadState(ofBook:)` first.
    public func fileURL(of id: BookID) throws -> URL {
        layout.url(try book(id).path)
    }

    /// Call before opening a Book: if iCloud hasn't downloaded it yet, starts the download and returns
    /// `.downloading`; the watcher reports the path when it lands.
    public func downloadState(ofBook id: BookID) throws -> NoteDownloadState {
        let url = try fileURL(of: id)
        guard let state = try? NoteFileState(url) else { return .local }
        if state.isStale || state.needsDownload { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        return state.needsDownload ? .downloading : .local
    }

    // MARK: - Reading state

    /// The Book's synced state as on disk now (Reading position, last read time, Finished).
    public func bookState(of id: BookID) throws -> BookState {
        guard try index.indexedBook(id) != nil else { throw BookError.bookNotFound(id) }
        return readBookState(id)
    }

    /// Call when the reader opens a Book: records it as read now (so it joins Currently reading) and returns
    /// its state; restore the reader to `state.position` (`nil`: start at the beginning).
    @discardableResult
    public func openBook(_ id: BookID) throws -> BookState {
        try updateBookState(id) { $0.lastRead = clock.now() }
    }

    /// Writes the Reading position (and "last read = now") to the Book's state file. The reader calls this
    /// 2 s after the reader stops turning pages, and when it closes.
    @discardableResult
    public func saveReadingPosition(_ position: ReadingPosition, of id: BookID) throws -> Book {
        try updateBookState(id) {
            $0.position = position
            $0.lastRead = clock.now()
        }
        return try book(id)
    }

    /// Marks the Book Finished (it leaves Currently reading) or clears the mark. Doesn't touch the last read time.
    @discardableResult
    public func setFinished(_ finished: Bool, for id: BookID) throws -> Book {
        try updateBookState(id) { $0.finished = finished }
        return try book(id)
    }

    // MARK: - Deleting

    /// Moves the Book file to the Trash. Its state file stays in `.folio/books/`, so a restore (or a re-import of
    /// the same file) gets its Reading position back.
    @discardableResult
    public func deleteBook(_ id: BookID) throws -> TrashItem {
        try mutation.withLock {
            guard let row = try index.indexedBook(id) else { throw BookError.bookNotFound(id) }
            let item = try moveToTrash(row.path, kind: .book)
            try index.removeBook(id)
            if let cover = row.cover { try? FileManager.default.removeItem(atPath: cover) }
            return item
        }
    }

    // MARK: - Helpers (call inside `mutation`)

    /// Where a restored Book goes: its original file name in `Books/`, with a number suffix on a clash.
    func restoredBookPath(for item: TrashItem) throws -> String {
        let name = (item.originalPath as NSString).lastPathComponent
        return try uniqueBookPath(named: (name as NSString).deletingPathExtension, extension: (name as NSString).pathExtension)
    }

    /// Indexes a Book file just moved back into `Books/` (Trash restore).
    func indexRestoredBook(at path: String) throws {
        let url = layout.url(path)
        guard let format = BookFormat(pathExtension: url.pathExtension) else { return }
        let id = try files.reading(url) { try BookID.of(fileAt: $0) }
        try indexBook(at: path, id: id, format: format)
    }

    /// Brings the `book` table in line with `Books/` and `.folio/books/`. Unchanged files (same size and
    /// modification time) aren't re-hashed. A file whose content matches an indexed Book at a path that's gone
    /// is that Book renamed; a second copy of an indexed Book is ignored. Files iCloud hasn't downloaded yet
    /// are asked for and picked up once they land (they can't be identified before).
    func reconcileBooks() throws {
        let rows = try index.indexedBooks()
        let rowsByPath = Dictionary(rows.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var claimed: [BookID: String] = [:]
        var changed: [(path: String, format: BookFormat, values: URLResourceValues)] = []

        for path in bookFiles() {
            let url = layout.url(path)
            guard let format = BookFormat(pathExtension: url.pathExtension),
                  let values = try? url.resourceValues(forKeys: Self.bookFileKeys) else { continue }
            let row = rowsByPath[path]
            if values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                if let row { claimed[row.id] = path }
                continue
            }
            if let row, row.size == Int64(values.fileSize ?? -1),
               row.modified == (values.contentModificationDate ?? .distantPast).timeIntervalSince1970 {
                claimed[row.id] = path
            } else {
                changed.append((path, format, values))
            }
        }
        // When two new files have the same content, the shorter name wins (Finder names copies "x copy", "x 2").
        changed.sort { ($0.path.count, $0.path) < ($1.path.count, $1.path) }
        for file in changed {
            let id = try files.reading(layout.url(file.path)) { try BookID.of(fileAt: $0) }
            guard claimed[id] == nil else { continue } // another copy of a Book already on the shelf
            try indexBook(at: file.path, id: id, format: file.format)
            claimed[id] = file.path
        }
        for row in rows where claimed[row.id] == nil {
            try index.removeBook(row.id)
            if let cover = row.cover { try? FileManager.default.removeItem(atPath: cover) }
        }
        for row in try index.indexedBooks() {
            let modified = bookStateModificationTime(row.id)
            if modified != row.stateModified {
                try index.updateBookState(row.id, modified == nil ? nil : readBookState(row.id), stateModified: modified)
            }
        }
    }

    /// Whether a reconcile scope can include changes to Books or their state files.
    static func scopeTouchesBooks(_ scope: ReconcileScope) -> Bool {
        guard case .paths(let paths) = scope else { return true }
        return paths.contains { path in
            let components = path.split(separator: "/").map(String.init)
            guard let first = components.first else { return true }
            return first == VaultLayout.books || (first == VaultLayout.folio && (components.count == 1 || components[1] == "books"))
        }
    }

    private static let bookFileKeys: Set<URLResourceKey> = [
        .fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
    ]

    /// Reads the file's metadata, caches its cover on this device, reads its state file, and records it all.
    @discardableResult
    private func indexBook(at path: String, id: BookID, format: BookFormat) throws -> IndexedBook {
        let url = layout.url(path)
        let metadata = try files.reading(url) { BookMetadata.read(from: $0, format: format) }
        let values = try url.resourceValues(forKeys: Self.bookFileKeys)
        let stateModified = bookStateModificationTime(id)
        let state = stateModified == nil ? BookState() : readBookState(id)
        let row = IndexedBook(
            id: id, path: path,
            title: metadata.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
            author: metadata.author, format: format,
            cover: cacheCover(metadata, of: id)?.path(percentEncoded: false),
            lastRead: state.lastRead?.timeIntervalSince1970, finished: state.finished,
            size: Int64(values.fileSize ?? 0),
            modified: (values.contentModificationDate ?? .distantPast).timeIntervalSince1970,
            stateModified: stateModified)
        try index.upsertBook(row)
        return row
    }

    /// Covers live next to the index (this device only): `<index name>-covers/<bookId>.<ext>`.
    private var coverCacheDirectory: URL {
        let indexURL = URL(filePath: index.db.path)
        return indexURL.deletingLastPathComponent()
            .appending(path: indexURL.deletingPathExtension().lastPathComponent + "-covers", directoryHint: .isDirectory)
    }

    private func cacheCover(_ metadata: BookMetadata, of id: BookID) -> URL? {
        guard let data = metadata.cover else { return nil }
        let url = coverCacheDirectory.appending(path: "\(id.rawValue).\(metadata.coverExtension ?? "img")")
        do {
            try FileManager.default.createDirectory(at: coverCacheDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// `Books/<name>.<ext>`, with " 2", " 3", … if a file of that name and extension is already there.
    private func uniqueBookPath(named rawName: String, extension ext: String) throws -> String {
        let name = Titles.sanitize(rawName) ?? "Book"
        let taken = Set(bookFiles()
            .map { ($0 as NSString).lastPathComponent }
            .filter { ($0 as NSString).pathExtension.lowercased() == ext.lowercased() }
            .map { ($0 as NSString).deletingPathExtension })
        return "\(VaultLayout.books)/\(Titles.unique(name, taken: taken)).\(ext)"
    }

    /// Vault-relative paths of the visible `.pdf` / `.epub` files directly in `Books/` (the Bookshelf is flat).
    private func bookFiles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: layout.url(VaultLayout.books).path)) ?? []
        return names
            .filter { !$0.hasPrefix(".") && BookFormat(pathExtension: ($0 as NSString).pathExtension) != nil }
            .sorted()
            .map { "\(VaultLayout.books)/\($0)" }
    }

    // MARK: State files

    private func bookStateURL(_ id: BookID) -> URL {
        layout.url("\(Self.bookStateDirectory)/\(id.rawValue).json")
    }

    private func bookStateModificationTime(_ id: BookID) -> Double? {
        let url = bookStateURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (try? files.modificationDate(url))?.timeIntervalSince1970
    }

    /// The state on disk; a missing or unreadable file means "never opened".
    private func readBookState(_ id: BookID) -> BookState {
        guard let data = try? files.read(bookStateURL(id)) else { return BookState() }
        return (try? BookState.decode(data)) ?? BookState()
    }

    @discardableResult
    private func updateBookState(_ id: BookID, _ change: (inout BookState) -> Void) throws -> BookState {
        try mutation.withLock {
            guard try index.indexedBook(id) != nil else { throw BookError.bookNotFound(id) }
            var state = readBookState(id)
            change(&state)
            try files.write(try state.encoded(), to: bookStateURL(id))
            try index.updateBookState(id, state, stateModified: bookStateModificationTime(id))
            return state
        }
    }
}

extension CoordinatedFiles {
    /// Runs `body` with coordinated read access to the file (iCloud may make it wait).
    func reading<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    /// Copies a file into the Vault (coordinated on both sides). The destination must not exist.
    func copy(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: source, options: [], writingItemAt: destination, options: [.forReplacing],
            error: &coordinationError
        ) { source, destination in
            do {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError { throw error }
    }
}
