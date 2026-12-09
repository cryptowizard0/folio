import CryptoKit
import Foundation

/// Reading and editing one Note by id, for the `folio` CLI (and anything else that edits Notes without an open
/// editor). Unlike `save`, these never look at the index to decide whether the file changed under them (the CLI's
/// index is often behind): a write conflicts only when the caller passes an `expectedRevision` and the file's
/// `revision` differs. Checking it, keeping the front matter on disk and writing all happen inside one coordinated
/// write, so no other writer (Folio.app, another `folio` process, iCloud) can slip in between.
extension Vault {
    /// The Note read straight from its file: body, raw text with front matter, metadata and `revision`.
    /// Doesn't touch the index. Throws `.noteNotFound`, or `.noteNotDownloaded` if iCloud hasn't downloaded it yet.
    public func contents(of id: NoteID) throws -> NoteContents {
        let url = try readableNoteURL(id)
        let (data, modified) = try files.reading(url) { url in
            (try Data(contentsOf: url), try files.modificationDate(url))
        }
        return try withPin(contents(id, data: data, modified: modified))
    }

    /// Creates a Note titled `title` with `body` in one step, in the scope's Notebook (from All notes: Inbox,
    /// re-created if needed). The Title rules apply: illegal characters become `-`, a clash in the Notebook gets a
    /// number suffix, and an unusable title (empty) makes it an Untitled note. Throws `.bodyHasFrontMatter`
    /// (writing nothing) if `body` starts with front matter.
    public func createNote(in scope: NoteScope, title: String, body: String) throws -> NoteContents {
        try Self.checkHasNoFrontMatter(body)
        return try mutation.withLock {
            let notebook: String
            switch scope {
            case .allNotes: notebook = VaultLayout.inboxName
            case .notebook(let name): notebook = name
            }
            let directory = try existingNotebookDirectory(notebook)
            let path = try createNoteFile(in: directory, title: Titles.sanitize(title) ?? Titles.untitled(clock),
                                          data: Data(body.utf8))
            try indexFile(at: path, text: NoteText(body))
            return try contents(of: NoteID(path: path))
        }
    }

    /// Replaces the Note's whole body with `body`; the front matter on disk is kept. See `edit` for the rules.
    @discardableResult
    public func write(_ body: String, to id: NoteID, expectedRevision: String? = nil) throws -> NoteContents {
        try edit(id, .write(body), expectedRevision: expectedRevision)
    }

    /// Adds `text` to the end of the Note's body exactly as given (include any newline you want before or after
    /// it). See `edit` for the rules.
    @discardableResult
    public func append(_ text: String, to id: NoteID, expectedRevision: String? = nil) throws -> NoteContents {
        try edit(id, .append(text), expectedRevision: expectedRevision)
    }

    /// Replaces `target` with `replacement` in the Note's body (never in its front matter). `target` must occur
    /// exactly once, else `.replaceTextNotFound` / `.replaceTextNotUnique(occurrences:)` and nothing is written;
    /// with `all`, every occurrence is replaced (it must still occur at least once). See `edit` for the rules.
    @discardableResult
    public func replace(
        _ target: String, with replacement: String, in id: NoteID, all: Bool = false, expectedRevision: String? = nil
    ) throws -> NoteContents {
        try edit(id, .replace(target, with: replacement, all: all), expectedRevision: expectedRevision)
    }

    /// Applies `change` to the Note's body. Inside one coordinated write of the Note's file: checks
    /// `expectedRevision` (if given) against the file's bytes (`.revisionMismatch`), works out the new body from the
    /// body on disk, refuses a body that starts with front matter (`.bodyHasFrontMatter`), and writes it after the
    /// front matter on disk. Then updates the index. Never makes a Conflict copy: an external edit the index hasn't
    /// seen yet is simply part of the body being edited (unlike `save`, whose text comes from an editor that may not
    /// have seen it). Throws `.noteNotFound` / `.noteNotDownloaded` without writing.
    ///
    /// With `dryRun`, does every check and returns the contents the Note would have (its `revision` is the one the
    /// write would produce; `modified` is unchanged), but writes nothing and leaves the index alone.
    @discardableResult
    public func edit(
        _ id: NoteID, _ change: NoteEdit, expectedRevision: String? = nil, dryRun: Bool = false
    ) throws -> NoteContents {
        try mutation.withLock {
            let url = try readableNoteURL(id)
            func edited(_ current: Data) throws -> NoteText {
                if let expectedRevision {
                    let actual = Self.revision(of: current)
                    guard actual == expectedRevision else {
                        throw VaultError.revisionMismatch(id, expected: expectedRevision, actual: actual)
                    }
                }
                let onDisk = NoteText(String(decoding: current, as: UTF8.self))
                let body = try change.applied(to: onDisk.body)
                try Self.checkHasNoFrontMatter(body)
                return NoteText(frontMatter: onDisk.frontMatter, body: body)
            }
            if dryRun {
                let (text, modified) = try files.reading(url) { url in
                    (try edited(try Data(contentsOf: url)), try files.modificationDate(url))
                }
                return try withPin(contents(id, data: Data(text.text.utf8), modified: modified))
            }
            let text = try files.update(url) { data -> NoteText in
                guard let current = data else { throw VaultError.noteNotFound(id) }
                let text = try edited(current)
                data = Data(text.text.utf8)
                return text
            }
            try indexFile(at: id.path, text: text)
            return try withPin(contents(id, data: Data(text.text.utf8), modified: files.modificationDate(url)))
        }
    }

    /// Throws `.bodyHasFrontMatter` if `body` would be read back as front matter + body.
    static func checkHasNoFrontMatter(_ body: String) throws {
        guard NoteText(body).frontMatter.isEmpty else { throw VaultError.bodyHasFrontMatter }
    }

    /// The `revision` of a file's bytes: SHA-256, lower-case hex.
    static func revision(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Helpers

    /// The URL of the Note's file if it's there and downloaded.
    func readableNoteURL(_ id: NoteID) throws -> URL {
        let url = layout.url(id.path)
        guard NotePath(id.path) != nil, FileManager.default.fileExists(atPath: url.path) else {
            throw VaultError.noteNotFound(id)
        }
        if try fileState(at: id.path).needsDownload {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            throw VaultError.noteNotDownloaded(id)
        }
        return url
    }

    private func contents(_ id: NoteID, data: Data, modified: Date) throws -> NoteContents {
        guard let path = NotePath(id.path) else { throw VaultError.noteNotFound(id) }
        let raw = String(decoding: data, as: UTF8.self)
        let text = NoteText(raw)
        let note = Note(
            id: id, title: path.title, notebook: path.notebook, subpath: path.subpath,
            snippet: text.snippet, modified: modified, tags: text.tags)
        return NoteContents(note: note, body: text.body, rawText: raw, revision: Self.revision(of: data))
    }
}

extension NoteContents {
    func withPin(_ isPinned: Bool) -> NoteContents {
        var note = note
        note.isPinned = isPinned
        return NoteContents(note: note, body: body, rawText: rawText, revision: revision)
    }
}

extension Vault {
    func withPin(_ contents: NoteContents) throws -> NoteContents {
        contents.withPin(try withPin(contents.note).isPinned)
    }
}

/// One change to a Note's body, for `Vault.edit(_:_:expectedRevision:dryRun:)`.
public enum NoteEdit: Sendable, Equatable {
    /// Replace the whole body.
    case write(String)
    /// Add the text to the end exactly as given.
    case append(String)
    /// Add the text to the end on a line of its own: a newline goes before it unless the body is empty or already
    /// ends with one, and after it unless it already ends with one.
    case appendLine(String)
    /// Replace `target` with `replacement`: it must occur exactly once (`.replaceTextNotFound`,
    /// `.replaceTextNotUnique(occurrences:)`), or at least once with `all`, which replaces every occurrence.
    case replace(String, with: String, all: Bool)

    func applied(to body: String) throws -> String {
        switch self {
        case .write(let body):
            return body
        case .append(let text):
            return body + text
        case .appendLine(let text):
            let before = body.isEmpty || body.hasSuffix("\n") ? "" : "\n"
            let after = text.hasSuffix("\n") ? "" : "\n"
            return body + before + text + after
        case .replace(let target, let replacement, let all):
            let occurrences = target.isEmpty ? 0 : body.ranges(of: target).count
            guard occurrences > 0 else { throw VaultError.replaceTextNotFound }
            guard all || occurrences == 1 else { throw VaultError.replaceTextNotUnique(occurrences: occurrences) }
            return body.replacing(target, with: replacement)
        }
    }
}
