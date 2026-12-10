import Foundation

extension Vault {
    /// Moves a Note into the top level of `notebook` (drag onto the sidebar, or "移动到…").
    /// A clash with a Title already in that Notebook gets a number suffix. The file is moved, not
    /// rewritten, so its modification time is unchanged. Inbox is re-created if it was deleted.
    /// Moving a Note into the Notebook it already belongs to leaves it where it is.
    ///
    /// With `dryRun`, returns the Note as it would be after the move (its new id, suffix included) without moving
    /// anything, re-creating Inbox or touching the index; a missing Note or Notebook throws as usual.
    @discardableResult
    public func move(_ id: NoteID, to notebook: String, dryRun: Bool = false) throws -> Note {
        try mutation.withLock {
            try ensureVaultIsPresent()
            guard let current = NotePath(id.path), FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            if dryRun { return try plannedMove(of: current, to: notebook) }
            if current.notebook == notebook {
                return try withPin(index.note(at: id.path) ?? indexFile(at: id.path, text: readText(id)))
            }
            let directory = try existingNotebookDirectory(notebook)
            let newPath = try placingUniquely {
                let title = Titles.unique(current.title, taken: try titles(inNotebookOf: directory))
                let newPath = layout.notePath(directory: directory, title: title)
                try files.move(layout.url(id.path), to: layout.url(newPath))
                return newPath
            }
            try rebaseRelativeLinks(at: newPath, from: current.directory)
            try index.remove(paths: [id.path])
            try movePins(from: id.path, to: newPath)
            return try withPin(indexMovedNote(at: newPath))
        }
    }

    /// The Note `current` as `move` would leave it in `notebook`. Call inside `mutation`.
    private func plannedMove(of current: NotePath, to notebook: String) throws -> Note {
        let id = NoteID(path: current.path)
        var path = current.path
        if current.notebook != notebook {
            guard let directory = notebookDirectory(notebook)
                ?? (notebook == VaultLayout.inboxName ? layout.notebookPath(notebook) : nil)
            else { throw VaultError.notebookNotFound(notebook) }
            let title = Titles.unique(current.title, taken: try titles(inNotebookOf: directory))
            path = layout.notePath(directory: directory, title: title)
        }
        let known = try index.note(at: id.path) ?? contents(of: id).note
        guard let planned = NotePath(path) else { throw VaultError.noteNotFound(id) }
        // The pin moves with the Note, so it's looked up at the current path.
        return Note(
            id: NoteID(path: path), title: planned.title, notebook: planned.notebook, subpath: planned.subpath,
            snippet: known.snippet, modified: try files.modificationDate(layout.url(id.path)), tags: known.tags,
            isPinned: try withPin(known).isPinned)
    }

    /// Re-points the relative links (Attachments, other local files) in the Note Folio just moved to `path` from
    /// `oldDirectory`, so they still reach the same files. The file keeps its modification date: moving isn't
    /// editing. A Note iCloud hasn't downloaded yet is left as it is (reading it would block on the download).
    /// Call inside `mutation`.
    func rebaseRelativeLinks(at path: String, from oldDirectory: String) throws {
        guard let note = NotePath(path), note.directory != oldDirectory else { return }
        let url = layout.url(path)
        let state = try fileState(at: path)
        guard !state.needsDownload else { return }
        let text = try readText(NoteID(path: path))
        let body = RelativeLinks.rebase(text.body, from: oldDirectory, to: note.directory)
        guard body != text.body else { return }
        let rebased = NoteText(frontMatter: text.frontMatter, body: body)
        try files.write(Data(rebased.text.utf8), to: url, modificationDate: Date(timeIntervalSince1970: state.modified))
    }

    /// The Vault-relative directory of `notebook`; re-creates Inbox, throws `.notebookNotFound` if any other
    /// Notebook is missing (or `notebook` can't name one at all, such as `..`).
    /// Throws `.vaultMissing` if the whole Vault is gone. Call inside `mutation`.
    func existingNotebookDirectory(_ notebook: String) throws -> String {
        try ensureVaultIsPresent()
        if let directory = notebookDirectory(notebook) { return directory }
        guard notebook == VaultLayout.inboxName else { throw VaultError.notebookNotFound(notebook) }
        let directory = layout.notebookPath(notebook)
        try files.createDirectory(layout.url(directory))
        return directory
    }
}
