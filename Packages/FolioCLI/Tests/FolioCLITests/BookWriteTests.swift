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

    // MARK: finish

    /// The Book's state file, parsed.
    private func state(_ s: CLISandbox, _ id: String) throws -> JSON {
        try JSON(parsing: s.read(".folio/books/\(id).json"))
    }

    @Test("book finish 标记 Finished，不改动最后阅读时间与 Reading position")
    func finish() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("three-body", title: "三体")
        try s.writeBookState(id, #"{"finished": false, "lastRead": "2026-11-05T08:00:00Z", "position": {"page": 128}}"#)

        let r = try s.run("book", "finish", id, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["book"]["id"] == .string(id))
        #expect(try r.json()["book"]["finished"] == true)
        #expect(try r.json()["book"]["lastRead"] == "2026-11-05T08:00:00Z")
        #expect(try state(s, id)["finished"] == true)
        #expect(try state(s, id)["lastRead"] == "2026-11-05T08:00:00Z")
        #expect(try state(s, id)["position"]["page"] == 128)
        let reading = try s.run("book", "list", "--reading", "--no-sync", "--json")
        #expect(try reading.json()["books"].count == 0, "\(reading)")
    }

    @Test("book finish --undo 取消 Finished，Book 回到 Currently reading")
    func unfinish() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("sapiens", title: "人类简史")
        try s.writeBookState(id, #"{"finished": true, "lastRead": "2026-10-01T08:00:00Z", "position": {"page": 2}}"#)

        let r = try s.run("book", "finish", id, "--undo", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["book"]["finished"] == false)
        #expect(try state(s, id)["finished"] == false)
        #expect(try state(s, id)["lastRead"] == "2026-10-01T08:00:00Z")
        let reading = try s.run("book", "list", "--reading", "--no-sync", "--json")
        #expect(try reading.json()["books"].array.map { $0["id"].string } == [id], "\(reading)")
    }

    @Test("book finish 对从未打开的 Book 也可用，最后阅读时间仍为空；人类可读输出说明结果")
    func finishUnopened() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("sicp", title: "SICP")

        let r = try s.run("book", "finish", id, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["book"]["lastRead"] == .null)
        #expect(try state(s, id)["finished"] == true)
        let human = try s.run("book", "finish", id, "--undo")
        #expect(human.exitCode == 0, "\(human)")
        #expect(human.stdout.contains("SICP"))
    }

    @Test("book finish 不存在的 bookId 报 not_found（退出码 3）")
    func finishUnknown() throws {
        let s = try CLISandbox()

        let r = try s.run("book", "finish", "123-abc", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
    }

    // MARK: delete

    @Test("book delete 把 Book 文件移入 Trash，保留 .folio/books/ 下的阅读状态文件")
    func delete() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("three-body", title: "三体")
        try s.writeBookState(id, #"{"finished": false, "lastRead": "2026-11-05T08:00:00Z", "position": {"page": 128}}"#)

        let r = try s.run("book", "delete", id, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == false)
        #expect(j["book"]["id"] == .string(id))
        #expect(j["trashItem"]["kind"] == "book")
        #expect(j["trashItem"]["originalPath"] == "Books/three-body.pdf")
        #expect(!s.exists("Books/three-body.pdf"))
        let trashID = try #require(j["trashItem"]["id"].string)
        #expect(s.exists(".Trash/\(trashID)/three-body.pdf"))
        #expect(s.exists(".folio/books/\(id).json"))
        #expect(try s.run("book", "list", "--no-sync", "--json").json()["books"].count == 0)
    }

    @Test("book delete --dry-run 只预演：返回将移入 Trash 的 Book，不改动任何文件")
    func deleteDryRun() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("three-body", title: "三体")
        let before = s.contents(of: s.vault)

        let r = try s.run("book", "delete", id, "--dry-run", "--json")
        let human = try s.run("book", "delete", id, "--dry-run")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["dryRun"] == true)
        #expect(try r.json()["book"]["path"] == "Books/three-body.pdf")
        #expect(try r.json()["trashItem"] == .null)
        #expect(human.exitCode == 0, "\(human)")
        #expect(human.stdout.contains("三体"))
        #expect(s.contents(of: s.vault) == before)
    }

    @Test("book delete 不存在的 bookId 报 not_found（退出码 3），--dry-run 也一样")
    func deleteUnknown() throws {
        let s = try CLISandbox()

        let r = try s.run("book", "delete", "123-abc", "--json")
        let dryRun = try s.run("book", "delete", "123-abc", "--dry-run", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
        #expect(dryRun.exitCode == 3, "\(dryRun)")
    }

    @Test("trash restore 把删除的 Book 放回 Books/ 原文件名，Reading position 随之恢复")
    func restoreDeletedBook() throws {
        let s = try CLISandbox()
        let id = try s.addPDFBook("three-body", title: "三体")
        try s.writeBookState(id, #"{"finished": false, "lastRead": "2026-11-05T08:00:00Z", "position": {"page": 128}}"#)
        let deleted = try s.run("book", "delete", id, "--json")
        let trashID = try #require(try deleted.json()["trashItem"]["id"].string, "\(deleted)")

        let r = try s.run("trash", "restore", trashID, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["restoredTo"] == "Books/three-body.pdf")
        #expect(try r.json()["item"]["kind"] == "book")
        let info = try s.run("book", "info", id, "--json")
        #expect(try info.json()["path"] == "Books/three-body.pdf", "\(info)")
        #expect(try info.json()["position"]["page"] == 128)
    }
}
