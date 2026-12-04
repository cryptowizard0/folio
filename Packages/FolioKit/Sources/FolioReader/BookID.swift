import CryptoKit
import Foundation

/// Identifies a Book by its content, so it is stable across devices and survives renames:
/// `<file size in bytes>-<SHA-256 of the first 1 MB, hex>`. Also the name of its state file
/// (`.folio/books/<bookId>.json`). Two files with the same content are the same Book.
public struct BookID: RawRepresentable, Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// How much of the file's start is hashed.
    public static let hashedPrefixLength = 1 << 20

    /// Reads the file's size and first 1 MB. Blocks on I/O.
    public static func of(fileAt url: URL) throws -> BookID {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        let prefix = try handle.read(upToCount: hashedPrefixLength) ?? Data()
        let hex = SHA256.hash(data: prefix).map { String(format: "%02x", $0) }.joined()
        return BookID(rawValue: "\(size)-\(hex)")
    }

    public var description: String { rawValue }
    public static func < (a: BookID, b: BookID) -> Bool { a.rawValue < b.rawValue }
}

/// The kinds of file the Bookshelf takes, by file extension.
public enum BookFormat: String, Hashable, Sendable, Codable, CaseIterable {
    case pdf
    case epub

    /// `nil` for anything other than `.pdf` / `.epub` (any letter case).
    public init?(pathExtension: String) {
        self.init(rawValue: pathExtension.lowercased())
    }
}
