import Foundation
import Testing
import FolioCore
import FolioReader

@Suite("Book 的 Trash 与搜索")
struct BookTrashAndSearchTests {
    @Test("删除的 Book 进 Trash；恢复后回到 Books，Reading position 还在")
    func aDeletedBookCanBeRestoredWithItsReadingPosition() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "sicp.pdf")
        try TestBooks.pdf(at: source, title: "SICP")
        let book = try t.vault.importBook(from: source).book
        try t.vault.saveReadingPosition(.page(9), of: book.id)

        let item = try t.vault.deleteBook(book.id)

        #expect(item.kind == .book)
        #expect(item.name == "sicp")
        #expect(item.originalPath == "Books/sicp.pdf")
        #expect(!t.exists("Books/sicp.pdf"))
        #expect(try t.vault.books().isEmpty)
        #expect(try t.vault.currentlyReading().isEmpty)
        #expect(try t.vault.trashItems() == [item])
        try t.vault.reconcile()
        #expect(try t.vault.books().isEmpty)

        let restored = try t.vault.restore(item.id)

        #expect(restored == "Books/sicp.pdf")
        #expect(try t.vault.books().map(\.id) == [book.id])
        #expect(try t.vault.currentlyReading().map(\.id) == [book.id])
        #expect(try t.vault.openBook(book.id).position == .page(9))
        #expect(try t.vault.trashItems().isEmpty)
    }

    @Test("恢复 Book 时 Books 里已有同名文件，恢复出来的加数字后缀")
    func restoringABookOntoATakenNameAddsASuffix() throws {
        let t = try TestVault()
        let first = t.downloads.appending(path: "a/notes.pdf")
        let second = t.downloads.appending(path: "b/notes.pdf")
        try TestBooks.pdf(at: first, title: "一", pages: 1)
        try TestBooks.pdf(at: second, title: "二", pages: 2)
        let book = try t.vault.importBook(from: first).book
        let item = try t.vault.deleteBook(book.id)
        _ = try t.vault.importBook(from: second)

        #expect(try t.vault.restore(item.id) == "Books/notes 2.pdf")
        #expect(try t.vault.books().map(\.title) == ["二", "一"])
    }

    @Test("搜索结果里「书」单独一组，只按书名和作者匹配")
    func searchFindsBooksByTitleAndAuthorOnly() throws {
        let t = try TestVault()
        let one = t.downloads.appending(path: "sapiens.epub")
        let two = t.downloads.appending(path: "sicp.pdf")
        try TestBooks.epub(at: one, title: "人类简史", author: "尤瓦尔·赫拉利")
        try TestBooks.pdf(at: two, title: "Structure and Interpretation", author: "Abelson")
        _ = try t.vault.importBook(from: one)
        _ = try t.vault.importBook(from: two)
        try t.write("Notebooks/读书/笔记.md", "人类简史读后感")
        try t.vault.reconcile()

        let byTitle = try t.vault.search("人类简史")
        #expect(byTitle.books.map(\.book.title) == ["人类简史"])
        #expect(byTitle.notes.map(\.note.title) == ["笔记"])
        #expect(try t.vault.search("赫拉").books.map(\.book.title) == ["人类简史"])
        #expect(try t.vault.search("abelson").books.map(\.book.title) == ["Structure and Interpretation"])
        #expect(try t.vault.search("sapiens").books.isEmpty) // the file name isn't searched
        #expect(try t.vault.search("第一章").books.isEmpty)  // nor the Book's text
        let booksOnly = try t.vault.search("Interpretation")
        #expect(booksOnly.notes.isEmpty && !booksOnly.isEmpty)
    }
}
