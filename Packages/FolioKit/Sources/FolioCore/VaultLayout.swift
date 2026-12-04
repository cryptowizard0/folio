import Foundation

/// The on-disk conventions of a Vault (docs/MVP.md §3.1). Paths inside the Vault are
/// "/"-separated and relative to the Vault root, e.g. `Notebooks/工作/周报.md`.
struct VaultLayout: Sendable {
    static let notebooks = "Notebooks"
    static let attachments = "Attachments"
    static let books = "Books"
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

    /// Builds the relative path of a Note file in `directory` (a Vault-relative directory path).
    func notePath(directory: String, title: String) -> String {
        "\(directory)/\(title).\(Self.noteExtension)"
    }
}
