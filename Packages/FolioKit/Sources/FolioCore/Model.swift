import Foundation

/// A top-level folder under `Notebooks/`. Identified by its folder name.
public struct Notebook: Hashable, Sendable, Identifiable {
    public let name: String
    public var id: String { name }
    public var isInbox: Bool { name == Notebook.inboxName }

    public static let inboxName = VaultLayout.inboxName

    public init(name: String) {
        self.name = name
    }
}

/// Identifies a Note by its Vault-relative path (`Notebooks/工作/周报.md`).
/// The path changes when the Note is renamed or moved; those operations return the new Note.
public struct NoteID: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public let path: String

    public init(path: String) {
        self.path = path
    }

    public var description: String { path }

    /// This Note's id after Folio renamed its Notebook `notebook` to `newName`; `nil` if it isn't in that Notebook.
    public func inRenamedNotebook(_ notebook: String, to newName: String) -> NoteID? {
        let oldPrefix = "\(VaultLayout.notebooks)/\(notebook)/"
        guard path.hasPrefix(oldPrefix) else { return nil }
        return NoteID(path: "\(VaultLayout.notebooks)/\(newName)/" + path.dropFirst(oldPrefix.count))
    }
    public static func < (a: NoteID, b: NoteID) -> Bool { a.path < b.path }
}

/// Which Notes a list shows.
public enum NoteScope: Hashable, Sendable {
    /// Every Note in the Vault, including Notes outside any Notebook.
    case allNotes
    /// The Notes of one Notebook, including those in sub-folders created by other tools.
    case notebook(String)
}

/// A Note as shown in a list. Comes from the index; never reads the file.
public struct Note: Hashable, Sendable, Identifiable {
    public let id: NoteID
    /// The file name without `.md`.
    public let title: String
    /// The Notebook the Note belongs to; `nil` for a Note directly under `Notebooks/` (All notes only).
    public let notebook: String?
    /// For a Note inside a sub-folder of its Notebook, the folder path below the Notebook (`2026/Q1`); otherwise `nil`.
    public let subpath: String?
    /// The start of the body (front matter excluded), whitespace collapsed.
    public let snippet: String
    /// The file's modification date.
    public let modified: Date
    /// The `tags` from the Note's front matter (read only; not shown in the MVP).
    public let tags: [String]
    /// Pinned Notes come first in every list. Stored in `.folio/pins.json`, not in the file or the index.
    public internal(set) var isPinned = false
}

/// Something `reconcile()` found had changed on disk.
public enum VaultChange: Hashable, Sendable {
    case noteAdded(NoteID)
    case noteRemoved(NoteID)
    /// The file changed on disk; an open editor without unsaved edits should reload it.
    case noteModified(NoteID)
    /// A version that lost — an external edit that collided with unsaved edits, or an iCloud conflict
    /// version — was saved as the Conflict copy `copy` next to `original`, which keeps the local text.
    case conflictCopyCreated(NoteID, of: NoteID)
    /// The Note was deleted or renamed outside Folio while it had unsaved edits: the local text was written back
    /// at its path (a rename's new file keeps the external version), so the open editor can carry on.
    case unsavedEditsKept(NoteID)
}

public enum VaultError: Error, Equatable, Sendable {
    case noteNotFound(NoteID)
    case notebookNotFound(String)
    /// Inbox can't be renamed or deleted in Folio.
    case inboxIsProtected
    case trashItemNotFound(String)
    /// The Vault folder (or its `Notebooks/`) is gone: moved, renamed or deleted while the app was running, or an
    /// unmounted disk. Nothing was changed and the index was kept; ask the user to pick the Vault again.
    case vaultMissing
}
