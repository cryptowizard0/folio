import Foundation
import Testing
import FolioCore
import FolioReader

@Suite("Bookshelf")
struct BookshelfTests {
    @Test("导入 PDF：复制进 Vault 的 Books，原文件不动；书名和作者取自 PDF 元数据，首页缩略图缓存在本机")
    func importingAPDFCopiesItIntoBooks() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "sicp.pdf")
        try TestBooks.pdf(at: source, title: "计算机程序的构造和解释", author: "Abelson")
        let original = try Data(contentsOf: source)

        let result = try t.vault.importBook(from: source)

        guard case .added(let book) = result else { Issue.record("expected .added, got \(result)"); return }
        #expect(book.path == "Books/sicp.pdf")
        #expect(book.title == "计算机程序的构造和解释")
        #expect(book.author == "Abelson")
        #expect(book.format == .pdf)
        #expect(book.lastRead == nil)
        #expect(!book.isFinished)
        #expect(try Data(contentsOf: t.url("Books/sicp.pdf")) == original)
        #expect(try Data(contentsOf: source) == original)
        let cover = try #require(book.coverURL)
        #expect(!cover.path.hasPrefix(t.root.path))
        #expect(try Data(contentsOf: cover).count > 0)
        #expect(try t.vault.books() == [book])
    }

    @Test("重复导入内容相同的书（哪怕文件名不同）提示「已在书架」，不再复制")
    func importingTheSameContentAgainSaysItIsAlreadyOnTheShelf() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "sicp.pdf")
        try TestBooks.pdf(at: source, title: "SICP")
        let renamedCopy = t.downloads.appending(path: "另一个名字.pdf")
        try FileManager.default.copyItem(at: source, to: renamedCopy)
        let first = try t.vault.importBook(from: source)

        let second = try t.vault.importBook(from: renamedCopy)

        #expect(second == .alreadyOnShelf(first.book))
        #expect(try t.files(in: "Books") == ["sicp.pdf"])
        #expect(try t.vault.books().count == 1)
    }

    @Test("内容不同但文件名相同的书都能导入，后来的加数字后缀")
    func aDifferentBookWithTheSameFileNameGetsASuffix() throws {
        let t = try TestVault()
        let one = t.downloads.appending(path: "a/notes.pdf")
        let two = t.downloads.appending(path: "b/notes.pdf")
        try TestBooks.pdf(at: one, title: "一", pages: 1)
        try TestBooks.pdf(at: two, title: "二", pages: 2)

        _ = try t.vault.importBook(from: one)
        let result = try t.vault.importBook(from: two)

        guard case .added(let book) = result else { Issue.record("expected .added"); return }
        #expect(book.path == "Books/notes 2.pdf")
        #expect(try t.vault.books().map(\.title) == ["二", "一"]) // pinyin: er < yi
    }

    @Test("导入 EPUB：书名、作者和封面取自 EPUB 元数据，封面缓存在本机")
    func importingAnEPUBReadsTitleAuthorAndCover() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "sapiens.epub")
        let cover = Data("fake png bytes".utf8)
        try TestBooks.epub(at: source, title: "人类简史", author: "尤瓦尔·赫拉利", cover: cover)

        let book = try t.vault.importBook(from: source).book

        #expect(book.format == .epub)
        #expect(book.path == "Books/sapiens.epub")
        #expect(book.title == "人类简史")
        #expect(book.author == "尤瓦尔·赫拉利")
        let coverURL = try #require(book.coverURL)
        #expect(!coverURL.path.hasPrefix(t.root.path))
        #expect(try Data(contentsOf: coverURL) == cover)
    }

    @Test("没有书名元数据时，书名用文件名")
    func aBookWithoutTitleMetadataIsNamedAfterItsFile() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "扫描版 讲义.pdf")
        try TestBooks.pdf(at: source)

        let book = try t.vault.importBook(from: source).book

        #expect(book.title == "扫描版 讲义")
        #expect(book.author == nil)
    }

    @Test("只能导入 EPUB 和 PDF")
    func onlyEPUBAndPDFCanBeImported() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "book.mobi")
        try FileManager.default.createDirectory(at: t.downloads, withIntermediateDirectories: true)
        try Data("mobi".utf8).write(to: source)

        #expect(throws: BookError.unsupportedFormat("mobi")) { try t.vault.importBook(from: source) }
        #expect(try t.files(in: "Books").isEmpty)
    }

    @Test("在其他设备上加入、在 Finder 里删掉的书，对账后反映到 Bookshelf；同一本书的第二份拷贝不重复列出")
    func booksAddedOrRemovedOutsideFolioShowUpAfterReconcile() throws {
        let t = try TestVault()
        try TestBooks.pdf(at: t.url("Books/synced.pdf"), title: "同步来的书")
        try TestBooks.epub(at: t.url("Books/other.epub"), title: "另一本", author: nil)
        try FileManager.default.copyItem(at: t.url("Books/synced.pdf"), to: t.url("Books/synced copy.pdf"))

        try t.vault.reconcile(.paths(["Books/synced.pdf", "Books/other.epub", "Books/synced copy.pdf"]))

        #expect(try t.vault.books().map(\.path) == ["Books/other.epub", "Books/synced.pdf"])

        try t.remove("Books/other.epub")
        try t.vault.reconcile()

        #expect(try t.vault.books().map(\.title) == ["同步来的书"])
    }
}
