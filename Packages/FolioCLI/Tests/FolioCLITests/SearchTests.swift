import Foundation
import Testing

@Suite("folio search")
struct SearchTests {
    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Notebooks/读书/人类简史.md", "智人通过认知革命成为地球霸主", modified: CLISandbox.date("2026-11-03 09:00"))
        try s.write("Notebooks/工作/周报.md", "本周读完了《人类简史》第一章", modified: CLISandbox.date("2026-11-04 09:00"))
        try s.write("Notebooks/工作/计划.md", "明年计划", modified: CLISandbox.date("2026-11-01 09:00"))
        try s.addPDFBook("sapiens", title: "人类简史", author: "尤瓦尔·赫拉利")
        return s
    }

    private func noteIDs(_ r: CLIResult) throws -> Set<String> {
        Set(try r.json()["notes"].array.compactMap { $0["id"].string })
    }

    @Test("默认同时检索 Note（标题与正文，带摘要片段）和 Book（书名与作者）")
    func searchesNotesAndBooks() throws {
        let s = try sandbox()

        let r = try s.run("search", "人类简史", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try noteIDs(r) == ["Notebooks/读书/人类简史.md", "Notebooks/工作/周报.md"])
        let hit = try r.json()["notes"].array.first { $0["id"] == "Notebooks/工作/周报.md" }
        #expect(hit?["snippet"].string?.contains("人类简史") == true)
        #expect(hit?["notebook"] == "工作")
        #expect(try r.json()["books"].array.map { $0["title"].string } == ["人类简史"])
        #expect(try r.json()["query"] == "人类简史")
    }

    @Test("按作者检索 Book；--type 限定 note 或 book")
    func typeFilter() throws {
        let s = try sandbox()

        let books = try s.run("search", "赫拉利", "--type", "book", "--json")
        let notesOnly = try s.run("search", "人类简史", "--type", "note", "--json")

        #expect(try books.json()["books"].count == 1, "\(books)")
        #expect(try books.json()["notes"].count == 0)
        #expect(try notesOnly.json()["books"].count == 0, "\(notesOnly)")
        #expect(try notesOnly.json()["notes"].count == 2)
    }

    @Test("--notebook 只检索该 Notebook 的 Note；--limit 限制条数")
    func notebookAndLimit() throws {
        let s = try sandbox()

        let inWork = try s.run("search", "人类简史", "--notebook", "工作", "--json")
        let limited = try s.run("search", "人类简史", "--type", "note", "--limit", "1", "--json")

        #expect(try noteIDs(inWork) == ["Notebooks/工作/周报.md"], "\(inWork)")
        #expect(try inWork.json()["books"].count == 0)
        #expect(try limited.json()["notes"].count == 1, "\(limited)")
    }

    @Test("1–2 字短词也能检索中文")
    func shortQuery() throws {
        let s = try sandbox()

        let r = try s.run("search", "计划", "--json")

        #expect(try noteIDs(r) == ["Notebooks/工作/计划.md"], "\(r)")
    }

    @Test("默认先对账，能搜到外部新写入的内容；--no-sync 时搜不到")
    func syncsFirst() throws {
        let s = try sandbox()
        try s.run("search", "预热")
        try s.write("Notebooks/工作/外部.md", "量子纠缠的笔记")

        let stale = try s.run("search", "量子纠缠", "--no-sync", "--json")
        let fresh = try s.run("search", "量子纠缠", "--json")

        #expect(try stale.json()["notes"].count == 0, "\(stale)")
        #expect(try noteIDs(fresh) == ["Notebooks/工作/外部.md"], "\(fresh)")
    }

    @Test("空查询、--type book 配 --notebook 是参数错误")
    func invalidArguments() throws {
        let s = try sandbox()

        #expect(try s.run("search", "  ", "--json").exitCode == 2)
        #expect(try s.run("search", "x", "--type", "book", "--notebook", "工作", "--json").exitCode == 2)
        #expect(try s.run("search", "x", "--type", "video", "--json").exitCode == 2)
    }

    @Test("人类可读输出列出 Note 与 Book")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("search", "人类简史")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("Notebooks/工作/周报.md"))
        #expect(r.stdout.contains("Books/sapiens.pdf"))
    }
}
