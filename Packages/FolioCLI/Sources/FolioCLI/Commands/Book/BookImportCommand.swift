import ArgumentParser
import Foundation
import FolioCore
import FolioReader

/// `folio book import <file>`: copies an EPUB or PDF into `Books/` (the original stays where it is). Books are
/// identified by content, so a file whose content is already on the Bookshelf (under any name, or synced in from
/// another device) isn't copied again: the result says `alreadyOnShelf` and gives that Book. That isn't an error.
///
/// Named `…Command`, unlike its siblings, because FolioCore already has a `BookImport` (like `NoteEditCommand`).
struct BookImportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "import",
        abstract: "Import an EPUB or PDF onto the Bookshelf (a file already there, by content, isn't copied again).")

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The .epub or .pdf file (outside the Vault).", valueName: "file"))
    var file: String

    func run() throws {
        let session = try global.openVault()
        let source = session.environment.resolve(file, directoryHint: .notDirectory)
        guard BookFormat(pathExtension: source.pathExtension) != nil else {
            throw BookError.unsupportedFormat(source.pathExtension)
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw CLIError.notFound("No file at '\(source.path)'.")
        }

        let imported = try session.vault.importBook(from: source)
        let result = Result(imported)
        try global.output.emit(result) {
            let book = result.book
            return result.alreadyOnShelf
                ? "Already on the Bookshelf: \(book.title) (\(book.path), \(book.id))"
                : "Imported \(book.title) to \(book.path) (\(book.id))"
        }
    }

    struct Result: Encodable {
        /// `true`: a Book with the same content was already on the Bookshelf and nothing was copied; `book` is that Book.
        let alreadyOnShelf: Bool
        let book: BookPayload

        init(_ imported: FolioCore.BookImport) {
            switch imported {
            case .added(let book):
                alreadyOnShelf = false
                self.book = BookPayload(book)
            case .alreadyOnShelf(let book):
                alreadyOnShelf = true
                self.book = BookPayload(book)
            }
        }
    }
}
