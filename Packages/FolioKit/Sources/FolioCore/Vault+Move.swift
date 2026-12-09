import Foundation

extension Vault {
    /// Moves a Note into the top level of `notebook` (drag onto the sidebar, or "移动到…").
    /// A clash with a Title already in that Notebook gets a number suffix. The file is moved, not
    /// rewritten, so its modification time is unchanged. Inbox is re-created if it was deleted.
    /// Moving a Note into the Notebook it already belongs to leaves it where it is.
    @discardableResult
    public func move(_ id: NoteID, to notebook: String) throws -> Note {
        try mutation.withLock {
            try ensureVaultIsPresent()
            guard let current = NotePath(id.path), FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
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

    /// The Vault-relative directory of `notebook`; re-creates Inbox, throws if any other Notebook is missing.
    /// Throws `.vaultMissing` if the whole Vault is gone. Call inside `mutation`.
    func existingNotebookDirectory(_ notebook: String) throws -> String {
        try ensureVaultIsPresent()
        let directory = layout.notebookPath(notebook)
        if isDirectory(directory) { return directory }
        guard notebook == VaultLayout.inboxName else { throw VaultError.notebookNotFound(notebook) }
        try files.createDirectory(layout.url(directory))
        return directory
    }
}
