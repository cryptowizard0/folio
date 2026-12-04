import Foundation

/// Something in the Trash: a deleted Note, Notebook or Book.
///
/// On disk: `.Trash/<id>/<original file or folder name>`, listed in `.Trash/manifest.json`.
/// The manifest is part of the Vault (it syncs), so its format is versioned and only ever extended.
public struct TrashItem: Hashable, Sendable, Identifiable, Codable {
    /// What was deleted. Decides where a restore goes and what gets re-indexed.
    public enum Kind: String, Hashable, Sendable, Codable {
        case note
        case notebook
        /// A Book file from `Books/` (ticket #6); restored into `Books/`, keeping its Reading position.
        case book
    }

    /// The item's folder name under `.Trash/` (`20261204-153000 周报`); unique within the Trash.
    public let id: String
    public let kind: Kind
    /// The Vault-relative path it had before deletion (`Notebooks/工作/周报.md`, `Notebooks/工作`).
    public let originalPath: String
    public let deletedAt: Date

    /// What the Trash view shows: a Note's Title, a Notebook's name (a Book's file name without extension).
    public var name: String {
        Self.name(of: originalPath, kind: kind)
    }

    /// For a deleted Note, the Notebook and sub-folder it was in (`工作/2026`); `nil` for a Note that was outside
    /// any Notebook, and for a Notebook or Book.
    public var originalFolder: String? {
        guard kind == .note, let note = NotePath(originalPath), let notebook = note.notebook else { return nil }
        return [notebook, note.subpath].compactMap { $0 }.joined(separator: "/")
    }

    static func name(of originalPath: String, kind: Kind) -> String {
        let last = (originalPath as NSString).lastPathComponent
        return kind == .notebook ? last : (last as NSString).deletingPathExtension
    }

    /// Where the deleted file or folder sits now, relative to the Vault.
    var trashPath: String {
        "\(VaultLayout.trash)/\(id)/\((originalPath as NSString).lastPathComponent)"
    }
}

/// `.Trash/manifest.json`.
struct TrashManifest: Codable {
    static let currentVersion = 1
    var version = currentVersion
    var items: [TrashItem] = []
}
