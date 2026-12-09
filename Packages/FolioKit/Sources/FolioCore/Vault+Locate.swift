import Foundation

extension Vault {
    /// The one Note `address` names; never guesses.
    /// - `.id`: the Note at that path (`.noteNotFound` if there's no such file).
    /// - `.title(_, notebook:)`: searched on disk in that Notebook and its sub-folders, without reconciling
    ///   (`.notebookNotFound` if the Notebook folder doesn't exist).
    /// - `.title(_, notebook: nil)`: searched in the index across the whole Vault, so reconcile first if the index
    ///   may be behind the disk.
    ///
    /// Titles match case-insensitively. No match throws `.titleNotFound`; several throw `.ambiguousTitle` with every
    /// candidate's id.
    public func locate(_ address: NoteAddress) throws -> NoteID {
        switch address {
        case .id(let id):
            guard NotePath(id.path) != nil, FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
                throw VaultError.noteNotFound(id)
            }
            return id
        case .title(let title, let notebook?):
            let directory = layout.notebookPath(notebook)
            guard isDirectory(directory) else { throw VaultError.notebookNotFound(notebook) }
            return try single(title, notebook: notebook, among: noteFiles(under: directory))
        case .title(let title, nil):
            return try single(title, notebook: nil, among: index.notes(in: .allNotes).map(\.id.path))
        }
    }

    private func single(_ title: String, notebook: String?, among paths: [String]) throws -> NoteID {
        let key = Titles.key(title)
        let matches = paths.filter { NotePath($0).map { Titles.key($0.title) == key } ?? false }.sorted()
        switch matches.count {
        case 0: throw VaultError.titleNotFound(title, notebook: notebook)
        case 1: return NoteID(path: matches[0])
        default: throw VaultError.ambiguousTitle(title, candidates: matches.map(NoteID.init(path:)))
        }
    }
}
