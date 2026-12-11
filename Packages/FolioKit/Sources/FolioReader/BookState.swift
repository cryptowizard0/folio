import Foundation

/// Where a Book was last read (GLOSSARY: Reading position). Synced in the Book's state file.
///
/// JSON (docs/dev/MVP.md §3.1): a PDF position is `{ "page": 128 }` (0-based page index, as PDFKit counts);
/// an EPUB position is `{ "spine": 7, "progression": 0.42 }` (0-based spine item index; progress through
/// that item, 0–1).
public enum ReadingPosition: Hashable, Sendable, Codable {
    /// A PDF page, 0-based.
    case page(Int)
    /// An EPUB spine item (0-based) and how far through it, 0–1.
    case epub(spine: Int, progression: Double)

    private enum CodingKeys: String, CodingKey {
        case page, spine, progression
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let page = try container.decodeIfPresent(Int.self, forKey: .page) {
            self = .page(page)
        } else {
            let spine = try container.decode(Int.self, forKey: .spine)
            let progression = try container.decodeIfPresent(Double.self, forKey: .progression) ?? 0
            self = .epub(spine: spine, progression: min(max(progression, 0), 1))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .page(let page):
            try container.encode(page, forKey: .page)
        case .epub(let spine, let progression):
            try container.encode(spine, forKey: .spine)
            try container.encode(min(max(progression, 0), 1), forKey: .progression)
        }
    }
}

/// A Book's state file, `.folio/books/<bookId>.json`: one file per Book, so two devices reading different
/// Books never write the same file. Synced with the Vault.
/// `{ "finished" : false, "lastRead" : "2026-12-04T07:30:12Z", "position" : { "page" : 128 } }`
public struct BookState: Hashable, Sendable, Codable {
    /// `nil` until the Book has been read somewhere.
    public var position: ReadingPosition?
    /// When the Book was last opened or read; `nil` if never opened. Currently reading is ordered by it.
    public var lastRead: Date?
    /// Set and cleared by the user only, never inferred from the position.
    public var finished: Bool

    public init(position: ReadingPosition? = nil, lastRead: Date? = nil, finished: Bool = false) {
        self.position = position
        self.lastRead = lastRead
        self.finished = finished
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // An unreadable position (e.g. written by a newer Folio) just means "start at the beginning".
        position = try? container.decodeIfPresent(ReadingPosition.self, forKey: .position)
        lastRead = try container.decodeIfPresent(Date.self, forKey: .lastRead)
        finished = try container.decodeIfPresent(Bool.self, forKey: .finished) ?? false
    }

    /// Reads the state file format (ISO 8601 dates).
    public static func decode(_ data: Data) throws -> BookState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BookState.self, from: data)
    }

    /// Writes the state file format (ISO 8601 dates, sorted keys).
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
