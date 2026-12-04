import Foundation

extension Vault {
    /// Moves a Note into the top level of `notebook` (drag onto the sidebar, or "移动到…").
    /// A clash with a Title already in that Notebook gets a number suffix. The file is moved, not
    /// rewritten, so its modification time is unchanged. Inbox is re-created if it was deleted.
    /// Moving a Note into the Notebook it already belongs to leaves it where it is.
    @discardableResult
    public func move(_ id: NoteID, to notebook: String) throws -> Note {
        try mutation.withLock {
            guard let current = NotePath(id.path), FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            if current.notebook == notebook {
                return try withPin(index.note(at: id.path) ?? indexFile(at: id.path, text: readText(id)))
            }
            let directory = try existingNotebookDirectory(notebook)
            let title = Titles.unique(current.title, taken: try titles(inNotebookOf: directory))
            let newPath = layout.notePath(directory: directory, title: title)
            try files.move(layout.url(id.path), to: layout.url(newPath))
            try index.remove(paths: [id.path])
            try movePins(from: id.path, to: newPath)
            return try withPin(indexFile(at: newPath, text: readText(NoteID(path: newPath))))
        }
    }

    /// The Vault-relative directory of `notebook`; re-creates Inbox, throws if any other Notebook is missing.
    func existingNotebookDirectory(_ notebook: String) throws -> String {
        let directory = layout.notebookPath(notebook)
        if notebook == VaultLayout.inboxName {
            try FileManager.default.createDirectory(at: layout.url(directory), withIntermediateDirectories: true)
        } else if !FileManager.default.fileExists(atPath: layout.url(directory).path) {
            throw VaultError.notebookNotFound(notebook)
        }
        return directory
    }
}
