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
