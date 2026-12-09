import Foundation
import Testing

@Suite("folio book import / finish / delete")
struct BookWriteTests {
    /// A folder outside the Vault to import Books from.
    private func downloads(_ s: CLISandbox) -> URL {
        s.base.appending(path: "Downloads", directoryHint: .isDirectory)
    }

    // MARK: import

    @Test("book import 把 PDF 复制进 Bookshelf，返回 Book（书名取自元数据），原文件保留")
    func importPDF() throws {
        let s = try CLISandbox()
        let file = downloads(s).appending(path: "sicp.pdf")
        try TestBooks.pdf(at: file, title: "SICP", author: "Abelson", pages: 2)
        let id = try TestBooks.bookID(of: file)

        let r = try s.run("book", "import", file.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["alreadyOnShelf"] == false)
        #expect(j["book"]["id"] == .string(id))
        #expect(j["book"]["title"] == "SICP")
        #expect(j["book"]["author"] == "Abelson")
        #expect(j["book"]["format"] == "pdf")
        #expect(j["book"]["path"] == "Books/sicp.pdf")
        #expect(j["book"]["finished"] == false)
        #expect(s.exists("Books/sicp.pdf"))
        #expect(FileManager.default.fileExists(atPath: file.path))
        let list = try s.run("book", "list", "--no-sync", "--json")
        #expect(try list.json()["books"].array.map { $0["id"].string } == [id], "\(list)")
    }

    @Test("book import 导入 EPUB，书名与作者取自元数据")
    func importEPUB() throws {
        let s = try CLISandbox()
        let file = downloads(s).appending(path: "three-body.epub")
        try TestBooks.epub(at: file, title: "三体", author: "刘慈欣")

        let r = try s.run("book", "import", file.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["book"]["id"] == .string(try TestBooks.bookID(of: file)))
        #expect(j["book"]["title"] == "三体")
        #expect(j["book"]["author"] == "刘慈欣")
        #expect(j["book"]["format"] == "epub")
        #expect(j["book"]["path"] == "Books/three-body.epub")
    }

    @Test("book import 按内容哈希去重：同一内容换个文件名再导入，返回 alreadyOnShelf 与已有 bookId，不复制")
    func importDeduplicates() throws {
        let s = try CLISandbox()
        let file = downloads(s).appending(path: "sicp.pdf")
        try TestBooks.pdf(at: file, title: "SICP")
        let copy = downloads(s).appending(path: "sicp 副本.pdf")
        try FileManager.default.copyItem(at: file, to: copy)
        try s.run("book", "import", file.path)

        let r = try s.run("book", "import", copy.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["alreadyOnShelf"] == true)
        #expect(try r.json()["book"]["id"] == .string(try TestBooks.bookID(of: file)))
        #expect(try r.json()["book"]["path"] == "Books/sicp.pdf")
        #expect(s.contents(of: s.url("Books")) == ["sicp.pdf"])
    }

    @Test("book import 也认出已从其他设备同步进 Books/ 但 CLI 索引还不知道的 Book")
    func importDeduplicatesAgainstSyncedBook() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("sicp", title: "SICP")
        let file = downloads(s).appending(path: "another name.pdf")
        try FileManager.default.createDirectory(at: downloads(s), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: s.url("Books/sicp.pdf"), to: file)

        let r = try s.run("book", "import", file.path, "--json")

        #expect(try r.json()["alreadyOnShelf"] == true, "\(r)")
        #expect(try r.json()["book"]["id"] == .string(id))
        #expect(s.contents(of: s.url("Books")) == ["sicp.pdf"])
    }

    @Test("book import 时 Books/ 里已有同名但内容不同的文件，新 Book 加数字后缀")
    func importNumbersOnNameClash() throws {
        let s = try CLISandbox()
        try s.addPDFBook("sicp", title: "SICP", pages: 2)
        let file = downloads(s).appending(path: "sicp.pdf")
        try TestBooks.pdf(at: file, title: "SICP 2nd", pages: 5)

        let r = try s.run("book", "import", file.path, "--json")

        #expect(try r.json()["alreadyOnShelf"] == false, "\(r)")
        #expect(try r.json()["book"]["path"] == "Books/sicp 2.pdf")
    }

    @Test("book import 接受相对当前目录的路径；人类可读输出说明导入结果")
    func importRelativePathHumanReadable() throws {
        let s = try CLISandbox()
        try TestBooks.pdf(at: downloads(s).appending(path: "sicp.pdf"), title: "SICP")

        let r = try s.run(["book", "import", "sicp.pdf"], in: downloads(s))
        let again = try s.run(["book", "import", "sicp.pdf"], in: downloads(s))

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("SICP"))
        #expect(r.stdout.contains("Books/sicp.pdf"))
        #expect(again.exitCode == 0, "\(again)")
        #expect(again.stdout.lowercased().contains("already on the bookshelf"), "\(again)")
    }

    @Test("book import 不支持的格式是参数错误（退出码 2）；文件不存在报 not_found（退出码 3）")
    func importErrors() throws {
        let s = try CLISandbox()
        let text = downloads(s).appending(path: "notes.txt")
        try s.write(text, "x")

        let unsupported = try s.run("book", "import", text.path, "--json")
        let missing = try s.run("book", "import", downloads(s).appending(path: "none.pdf").path, "--json")

        #expect(unsupported.exitCode == 2, "\(unsupported)")
        #expect(unsupported.errorCode == "invalid_arguments")
        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missing.errorCode == "not_found")
        #expect(s.contents(of: s.url("Books")).isEmpty)
    }
}
