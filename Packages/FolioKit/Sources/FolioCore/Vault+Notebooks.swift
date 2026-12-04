import Foundation

/// Creating and renaming Notebooks (deleting one moves it to the Trash: see `Vault+Trash.swift`).
/// Notebook names follow the Title rules: illegal characters (including `/`, so a Notebook can never be
/// nested) become `-`, and a clash with an existing Notebook (or Inbox) gets a number suffix.
extension Vault {
    static let defaultNotebookName = "新笔记本"

    /// ⌘⇧N: creates a top-level Notebook folder. An empty name becomes "新笔记本".
    @discardableResult
    public func createNotebook(named name: String) throws -> Notebook {
        try mutation.withLock {
            let wanted = Titles.sanitize(name) ?? Self.defaultNotebookName
            let unique = Titles.unique(wanted, taken: try notebookNames())
            try FileManager.default.createDirectory(
                at: layout.url(layout.notebookPath(unique)), withIntermediateDirectories: true)
            return Notebook(name: unique)
        }
    }

    /// Renames a Notebook's folder; its Notes (and their pins) go with it. Inbox can't be renamed.
    /// An empty name or the current name leaves it unchanged.
    @discardableResult
    public func renameNotebook(_ name: String, to newName: String) throws -> Notebook {
        try mutation.withLock {
            guard name != VaultLayout.inboxName else { throw VaultError.inboxIsProtected }
            let oldDirectory = layout.notebookPath(name)
            guard isDirectory(oldDirectory) else { throw VaultError.notebookNotFound(name) }
            guard let wanted = Titles.sanitize(newName), wanted != name else { return Notebook(name: name) }
            let unique = Titles.unique(wanted, taken: try notebookNames(), excluding: name)
            let newDirectory = layout.notebookPath(unique)
            try files.move(layout.url(oldDirectory), to: layout.url(newDirectory))
            try index.remove(paths: try index.notes(in: .notebook(name)).map(\.id.path))
            try indexNotes(under: newDirectory)
            try movePins(from: oldDirectory, to: newDirectory)
            return Notebook(name: unique)
        }
    }

    // MARK: - Helpers

    /// Every Notebook name, including Inbox even when its folder is missing.
    func notebookNames() throws -> Set<String> {
        Set(try notebooks().map(\.name))
    }

    /// Indexes every Note file under a Vault-relative directory (after Folio moved a folder there).
    func indexNotes(under directory: String) throws {
        for path in noteFiles(under: directory) {
            try indexFile(at: path, text: readText(NoteID(path: path)))
        }
    }

    func isDirectory(_ relativePath: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: layout.url(relativePath).path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
