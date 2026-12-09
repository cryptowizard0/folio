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
        try edit(id, expectedRevision: expectedRevision) { _ in body }
    }

    /// Adds `text` to the end of the Note's body exactly as given (include any newline you want before or after
    /// it). See `edit` for the rules.
    @discardableResult
    public func append(_ text: String, to id: NoteID, expectedRevision: String? = nil) throws -> NoteContents {
        try edit(id, expectedRevision: expectedRevision) { $0 + text }
    }

    /// Replaces `target` with `replacement` in the Note's body (never in its front matter). `target` must occur
    /// exactly once, else `.replaceTextNotFound` / `.replaceTextNotUnique(occurrences:)` and nothing is written;
    /// with `all`, every occurrence is replaced (it must still occur at least once). See `edit` for the rules.
    @discardableResult
    public func replace(
        _ target: String, with replacement: String, in id: NoteID, all: Bool = false, expectedRevision: String? = nil
    ) throws -> NoteContents {
        try edit(id, expectedRevision: expectedRevision) { body in
            let occurrences = target.isEmpty ? 0 : body.ranges(of: target).count
            guard occurrences > 0 else { throw VaultError.replaceTextNotFound }
            guard all || occurrences == 1 else { throw VaultError.replaceTextNotUnique(occurrences: occurrences) }
            return body.replacing(target, with: replacement)
        }
    }

    /// The common path of `write`, `append` and `replace`. Inside one coordinated write of the Note's file:
    /// checks `expectedRevision` (if given) against the file's bytes (`.revisionMismatch`), works out the new body
    /// from the body on disk, refuses a body that starts with front matter (`.bodyHasFrontMatter`), and writes it
    /// after the front matter on disk. Then updates the index. Never makes a Conflict copy: an external edit the
    /// index hasn't seen yet is simply part of the body being edited (unlike `save`, whose text comes from an
    /// editor that may not have seen it). Throws `.noteNotFound` / `.noteNotDownloaded` without writing.
    private func edit(
        _ id: NoteID, expectedRevision: String?, newBody: (String) throws -> String
    ) throws -> NoteContents {
        try mutation.withLock {
            let url = try readableNoteURL(id)
            let text = try files.update(url) { data -> NoteText in
                guard let current = data else { throw VaultError.noteNotFound(id) }
                if let expectedRevision {
                    let actual = Self.revision(of: current)
                    guard actual == expectedRevision else {
                        throw VaultError.revisionMismatch(id, expected: expectedRevision, actual: actual)
                    }
                }
                let onDisk = NoteText(String(decoding: current, as: UTF8.self))
                let body = try newBody(onDisk.body)
                try Self.checkHasNoFrontMatter(body)
                let text = NoteText(frontMatter: onDisk.frontMatter, body: body)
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
