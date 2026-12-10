import Foundation
import Testing

@Suite("folio book list / info")
struct BookTests {
    /// 三体 (read, page 129), 人类简史 (Finished), SICP (never opened).
    private func sandbox() throws -> (CLISandbox, threeBody: String, sapiens: String, sicp: String) {
        let s = try CLISandbox()
        let threeBody = try s.addPDFBook("three-body", title: "三体", author: "刘慈欣", pages: 2)
        let sapiens = try s.addPDFBook("sapiens", title: "人类简史", author: "赫拉利", pages: 3)
        let sicp = try s.addPDFBook("sicp", title: "SICP", pages: 4)
        try s.writeBookState(threeBody, #"{"finished": false, "lastRead": "2026-11-05T08:00:00Z", "position": {"page": 128}}"#)
        try s.writeBookState(sapiens, #"{"finished": true, "lastRead": "2026-10-01T08:00:00Z", "position": {"page": 2}}"#)
        return (s, threeBody, sapiens, sicp)
    }

    private func titles(_ r: CLIResult) throws -> [String?] {
        try r.json()["books"].array.map { $0["title"].string }
    }

    @Test("book list 按书名列出全部 Book，含作者、格式、路径、最后阅读时间与 Finished")
    func listsBooks() throws {
        let (s, threeBody, _, _) = try sandbox()

        let r = try s.run("book", "list", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try titles(r) == ["人类简史", "三体", "SICP"])
        let book = try r.json()["books"].array.first { $0["id"] == .string(threeBody) }
        #expect(book?["author"] == "刘慈欣")
        #expect(book?["format"] == "pdf")
        #expect(book?["path"] == "Books/three-body.pdf")
        #expect(book?["lastRead"] == "2026-11-05T08:00:00Z")
        #expect(book?["finished"] == false)
    }

    @Test("--reading 只列 Currently reading（打开过且未读完）；--finished 只列 Finished")
    func filters() throws {
        let (s, _, _, _) = try sandbox()

        let reading = try s.run("book", "list", "--reading", "--json")
        let finished = try s.run("book", "list", "--finished", "--json")

        #expect(try titles(reading) == ["三体"], "\(reading)")
        #expect(try titles(finished) == ["人类简史"], "\(finished)")
        #expect(try s.run("book", "list", "--reading", "--finished", "--json").exitCode == 2)
    }

    @Test("book info 返回元数据、Finished、最后阅读时间与 Reading position")
    func info() throws {
        let (s, threeBody, sapiens, sicp) = try sandbox()

        let r = try s.run("book", "info", threeBody, "--json")
        let done = try s.run("book", "info", sapiens, "--json")
        let unopened = try s.run("book", "info", sicp, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["id"] == .string(threeBody))
        #expect(j["title"] == "三体")
        #expect(j["finished"] == false)
        #expect(j["currentlyReading"] == true)
        #expect(j["lastRead"] == "2026-11-05T08:00:00Z")
        #expect(j["position"]["page"] == 128)
        #expect(j["position"]["description"] == "page 129")
        #expect(try done.json()["finished"] == true)
        #expect(try done.json()["currentlyReading"] == false)
        #expect(try unopened.json()["position"] == .null)
        #expect(try unopened.json()["lastRead"] == .null)
    }

    @Test("book info 读 EPUB 的 Reading position：章节序号与章内百分比")
    func epubPosition() throws {
        let (s, threeBody, _, _) = try sandbox()
        try s.writeBookState(threeBody, #"{"finished": false, "lastRead": "2026-11-06T08:00:00Z", "position": {"spine": 7, "progression": 0.42}}"#)

        let r = try s.run("book", "info", threeBody, "--json")

        #expect(try r.json()["position"]["spine"] == 7, "\(r)")
        #expect(try r.json()["position"]["progression"].double == 0.42)
    }

    @Test("book info 不扫 Note：外部新增的 Note 仍不在索引里")
    func infoDoesNotScanNotes() throws {
        let (s, threeBody, _, _) = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/工作/外部.md", "x")

        try s.run("book", "info", threeBody)
        let list = try s.run("note", "list", "--no-sync", "--json")

        #expect(try list.json()["notes"].count == 0, "\(list)")
    }

    @Test("不存在的 bookId 报 not_found（退出码 3）")
    func unknownBook() throws {
        let (s, _, _, _) = try sandbox()

        let r = try s.run("book", "info", "123-abc", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
    }

    @Test("人类可读的 book info 用 1 起算的页码")
    func infoHumanReadable() throws {
        let (s, threeBody, _, _) = try sandbox()

        let r = try s.run("book", "info", threeBody)

        #expect(r.stdout.contains("三体"), "\(r)")
        #expect(r.stdout.contains("page 129"))
    }
}

@Suite("folio trash list")
struct TrashListTests {
    @Test("列出 Trash 条目：id、类型、名称、原路径和删除时间，最近删除的在前")
    func listsTrash() throws {
        let s = try CLISandbox()
        try s.write(".Trash/20261101-090000 周报/周报.md", "x")
        try FileManager.default.createDirectory(at: s.url(".Trash/20261102-090000 旧项目/旧项目"), withIntermediateDirectories: true)
        try s.write(".Trash/manifest.json", """
            {"version": 1, "items": [
              {"id": "20261101-090000 周报", "kind": "note", "originalPath": "Notebooks/工作/周报.md", "deletedAt": "2025-11-01T09:00:00Z"},
              {"id": "20261102-090000 旧项目", "kind": "notebook", "originalPath": "Notebooks/旧项目", "deletedAt": "2025-11-02T09:00:00Z"}
            ]}
            """)

        let r = try s.run("trash", "list", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let items = try r.json()["items"]
        #expect(items.array.map { $0["id"].string } == ["20261102-090000 旧项目", "20261101-090000 周报"])
        #expect(items[0]["kind"] == "notebook")
        #expect(items[0]["name"] == "旧项目")
        #expect(items[1]["originalPath"] == "Notebooks/工作/周报.md")
        #expect(items[1]["deletedAt"] == "2025-11-01T09:00:00Z")
    }

    @Test("空 Trash：JSON 是空列表，人类可读输出为空")
    func emptyTrash() throws {
        let s = try CLISandbox()

        let json = try s.run("trash", "list", "--json")
        let human = try s.run("trash", "list")

        #expect(try json.json()["items"].count == 0, "\(json)")
        #expect(human.exitCode == 0)
    }
}
