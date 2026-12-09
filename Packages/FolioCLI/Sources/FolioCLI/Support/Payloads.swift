import Foundation
import FolioCore
import FolioReader

// The JSON shapes of the domain objects, shared by every command so a Note (Book, …) looks the same wherever it
// appears. Keys are camelCase; dates are ISO 8601 (UTC); ids are what other commands take back.

/// A Note as listed: `{id, title, notebook, subpath, modified, pinned, tags, snippet}`.
public struct NotePayload: Encodable, Sendable {
    /// The NoteID: its Vault-relative path (`Notebooks/工作/周报.md`).
    public let id: String
    public let title: String
    /// `null` for a Note outside any Notebook.
    public let notebook: String?
    /// The sub-folder path inside its Notebook, or `null`.
    public let subpath: String?
    public let modified: Date
    public let pinned: Bool
    public let tags: [String]
    public let snippet: String

    /// `snippet`: what to show instead of the start of the body (e.g. a search match).
    public init(_ note: Note, snippet: String? = nil) {
        id = note.id.path
        title = note.title
        notebook = note.notebook
        subpath = note.subpath
        modified = note.modified
        pinned = note.isPinned
        tags = note.tags
        self.snippet = snippet ?? note.snippet
    }

    private enum CodingKeys: String, CodingKey { case id, title, notebook, subpath, modified, pinned, tags, snippet }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(notebook, forKey: .notebook) // explicit null
        try c.encode(subpath, forKey: .subpath)
        try c.encode(modified, forKey: .modified)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(tags, forKey: .tags)
        try c.encode(snippet, forKey: .snippet)
    }

    /// Just enough to tell Notes apart (e.g. the candidates of an `ambiguous` error): `{id, title, notebook}`.
    public struct Reference: Encodable, Sendable {
        public let id: String
        public let title: String
        public let notebook: String?

        private enum CodingKeys: String, CodingKey { case id, title, notebook }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(notebook, forKey: .notebook)
        }

        public init(_ id: NoteID) {
            self.id = id.path
            let components = id.path.split(separator: "/").map(String.init)
            title = ((components.last ?? id.path) as NSString).deletingPathExtension
            notebook = components.count > 2 && components[0] == "Notebooks" ? components[1] : nil
        }

        var json: JSONValue {
            .object(["id": .string(id), "title": .string(title), "notebook": notebook.map(JSONValue.string) ?? .null])
        }
    }
}

/// A Notebook: `{name, isInbox}`.
public struct NotebookPayload: Encodable, Sendable {
    public let name: String
    public let isInbox: Bool

    public init(_ notebook: Notebook) {
        name = notebook.name
        isInbox = notebook.isInbox
    }
}

/// A Book: `{id, title, author, format, path, lastRead, finished}`.
public struct BookPayload: Encodable, Sendable {
    /// The BookID (`<size>-<sha256 of the first 1 MB>`).
    public let id: String
    public let title: String
    public let author: String?
    /// `epub` or `pdf`.
    public let format: String
    /// Vault-relative path of the file (`Books/SICP.pdf`).
    public let path: String
    public let lastRead: Date?
    public let finished: Bool

    public init(_ book: Book) {
        id = book.id.rawValue
        title = book.title
        author = book.author
        format = book.format.rawValue
        path = book.path
        lastRead = book.lastRead
        finished = book.isFinished
    }

    private enum CodingKeys: String, CodingKey { case id, title, author, format, path, lastRead, finished }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(author, forKey: .author) // explicit null
        try c.encode(format, forKey: .format)
        try c.encode(path, forKey: .path)
        try c.encode(lastRead, forKey: .lastRead)
        try c.encode(finished, forKey: .finished)
    }
}

/// A Reading position as stored in the Book's state file: PDF `{page}` (0-based page index), EPUB
/// `{spine, progression}` (0-based spine item, 0–1 through it), plus `description` for people (1-based).
public struct ReadingPositionPayload: Encodable, Sendable {
    public let page: Int?
    public let spine: Int?
    public let progression: Double?
    public let description: String

    public init(_ position: ReadingPosition) {
        switch position {
        case .page(let page):
            self.page = page
            spine = nil
            progression = nil
            description = "page \(page + 1)"
        case .epub(let spine, let progression):
            page = nil
            self.spine = spine
            self.progression = progression
            description = "chapter \(spine + 1), \(Int((progression * 100).rounded()))%"
        }
    }
}

/// A Trash item: `{id, kind, name, originalPath, deletedAt}`.
public struct TrashItemPayload: Encodable, Sendable {
    /// What `folio trash restore` takes.
    public let id: String
    /// `note`, `notebook` or `book`.
    public let kind: String
    public let name: String
    public let originalPath: String
    public let deletedAt: Date

    public init(_ item: TrashItem) {
        id = item.id
        kind = item.kind.rawValue
        name = item.name
        originalPath = item.originalPath
        deletedAt = item.deletedAt
    }
}
