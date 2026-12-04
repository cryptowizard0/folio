import Foundation
import FolioReader

/// A Book as the Bookshelf shows it. Comes from the index; never reads the Book file.
/// Identified by its content (`BookID`), so a rename keeps its identity and its Reading position.
public struct Book: Hashable, Sendable, Identifiable {
    public let id: BookID
    /// Vault-relative path of the file (`Books/SICP.pdf`). Changes on rename; `id` doesn't.
    public let path: String
    /// From the file's metadata, or the file name without extension.
    public let title: String
    public let author: String?
    public let format: BookFormat
    /// The cover image cached on this device (EPUB cover, or the PDF's first page); `nil` if there is none.
    public let coverURL: URL?
    /// When it was last opened or read on any device (from its state file); `nil` if never opened.
    public let lastRead: Date?
    public let isFinished: Bool
}

/// What `Vault.importBook(from:)` did.
public enum BookImport: Hashable, Sendable {
    /// Copied into `Books/`.
    case added(Book)
    /// A Book with the same content is already in the Vault ("已在书架"); nothing was copied.
    case alreadyOnShelf(Book)

    public var book: Book {
        switch self {
        case .added(let book), .alreadyOnShelf(let book): book
        }
    }
}

/// A Book whose title or author matched a search.
public struct BookSearchHit: Hashable, Sendable, Identifiable {
    public let book: Book
    public var id: BookID { book.id }
}

public enum BookError: Error, Equatable, Sendable {
    /// Only `.pdf` and `.epub` can be imported.
    case unsupportedFormat(String)
    case bookNotFound(BookID)
}
