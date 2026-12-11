import Foundation

/// The on-disk conventions of a Vault (docs/dev/MVP.md §3.1). Paths inside the Vault are
/// "/"-separated and relative to the Vault root, e.g. `Notebooks/工作/周报.md`.
/// Public only for the folder names other tools (the CLI) look in without going through a `Vault`.
public struct VaultLayout: Sendable {
    /// Where the Notebooks are (`Notebooks/<Notebook>/…`).
    public static let notebooks = "Notebooks"
    static let attachments = "Attachments"
    /// Where the Books are (directly in it, no sub-folders).
    public static let books = "Books"
    static let folio = ".folio"
    static let trash = ".Trash"
    static let inboxName = "收件箱"
    static let noteExtension = "md"

    /// Every directory the Vault keeps in place.
    static let directories = [notebooks, attachments, books, folio, trash]

    let root: URL

    func url(_ relativePath: String) -> URL {
        relativePath.isEmpty ? root : root.appending(path: relativePath)
    }

    func notebookPath(_ name: String) -> String {
        "\(Self.notebooks)/\(name)"
    }

    /// Whether `name` can name a Notebook at all: one visible folder directly under `Notebooks/`. Rules out an
    /// empty name, `/` (a nested or escaping path such as `../..`) and hidden names (`.`, `..`, `.folio`…), so a
    /// Notebook name can never reach outside `Notebooks/`.
    static func isNotebookName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.hasPrefix(".")
    }

    /// Builds the relative path of a Note file in `directory` (a Vault-relative directory path).
    func notePath(directory: String, title: String) -> String {
        "\(directory)/\(title).\(Self.noteExtension)"
    }
}
