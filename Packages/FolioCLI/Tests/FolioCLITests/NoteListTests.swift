import Foundation
import Testing

@Suite("folio note list")
struct NoteListTests {
    /// 工作/周报 (newest, tags 工作+周报), 读书/人类简史 (tags 读书), 工作/计划 (oldest, Pinned), 收件箱/随手记.
    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "---\ntags: [工作, 周报]\n---\n本周完成了 CLI", modified: CLISandbox.date("2026-11-04 09:00"))
        try s.write("Notebooks/读书/人类简史.md", "---\ntags: [读书]\n---\n认知革命", modified: CLISandbox.date("2026-11-03 09:00"))
        try s.write("Notebooks/收件箱/随手记.md", "买牛奶", modified: CLISandbox.date("2026-11-02 09:00"))
        try s.write("Notebooks/工作/计划.md", "明年计划", modified: CLISandbox.date("2026-11-01 09:00"))
        try s.write(".folio/pins.json", #"["Notebooks/工作/计划.md"]"#)
        return s
    }

    private func titles(_ r: CLIResult) throws -> [String?] {
        try r.json()["notes"].array.map { $0["title"].string }
    }

    @Test("默认列出 All notes：Pinned 在前，其余按修改时间从新到旧，带完整元数据")
    func listsAllNotes() throws {
        let s = try sandbox()

        let r = try s.run("note", "list", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try titles(r) == ["计划", "周报", "人类简史", "随手记"])
        let j = try r.json()
        #expect(j["total"] == 4)
        let first = j["notes"][1]
        #expect(first["id"] == "Notebooks/工作/周报.md")
        #expect(first["notebook"] == "工作")
        #expect(first["pinned"] == false)
        #expect(first["tags"] == .array(["工作", "周报"]))
        #expect(first["modified"] == "2026-11-04T09:00:00Z")
        #expect(first["snippet"] == "本周完成了 CLI")
        #expect(j["notes"][0]["pinned"] == true)
    }

    @Test("--notebook 只列该 Notebook；--sort title 按标题拼音排序")
    func notebookAndTitleSort() throws {
        let s = try sandbox()

        let r = try s.run("note", "list", "--notebook", "工作", "--sort", "title", "--json")

        #expect(try titles(r) == ["计划", "周报"], "\(r)")
    }

    @Test("--tag 可重复，要求全部 tag；--pinned 只列置顶")
    func tagAndPinnedFilters() throws {
        let s = try sandbox()

        let tagged = try s.run("note", "list", "--tag", "工作", "--tag", "周报", "--json")
        let pinned = try s.run("note", "list", "--pinned", "--json")

        #expect(try titles(tagged) == ["周报"], "\(tagged)")
        #expect(try titles(pinned) == ["计划"], "\(pinned)")
    }

    @Test("--limit 与 --offset 分页，total 是分页前的总数")
    func paging() throws {
        let s = try sandbox()

        let r = try s.run("note", "list", "--offset", "1", "--limit", "2", "--json")

        #expect(try titles(r) == ["周报", "人类简史"], "\(r)")
        #expect(try r.json()["total"] == 4)
        #expect(try r.json()["offset"] == 1)
    }

    @Test("不存在的 Notebook 报 not_found（退出码 3）")
    func unknownNotebook() throws {
        let s = try sandbox()

        let r = try s.run("note", "list", "--notebook", "不存在", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
    }

    @Test("负数或非法的 --limit 是参数错误（退出码 2）")
    func invalidLimit() throws {
        let s = try sandbox()

        #expect(try s.run("note", "list", "--limit", "-1", "--json").exitCode == 2)
        #expect(try s.run("note", "list", "--sort", "size", "--json").exitCode == 2)
    }

    @Test("默认先增量对账：外部新增的 Note 立刻可见；--no-sync 跳过对账、看到的是上次的索引")
    func syncsByDefaultUnlessNoSync() throws {
        let s = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/工作/外部新建.md", "从 Obsidian 写的")

        let stale = try s.run("note", "list", "--no-sync", "--json")
        let fresh = try s.run("note", "list", "--json")

        #expect(try !titles(stale).contains("外部新建"), "\(stale)")
        #expect(try titles(fresh).contains("外部新建"), "\(fresh)")
    }

    @Test("人类可读输出：每行一篇 Note，标出置顶和所在 Notebook")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "list", "--notebook", "工作")

        #expect(r.exitCode == 0, "\(r)")
        let lines = r.stdout.split(separator: "\n")
        try #require(lines.count == 2)
        #expect(lines[0].contains("计划") && lines[0].contains("📌") == false && lines[0].hasPrefix("*"))
        #expect(lines[1].contains("周报") && lines[1].contains("Notebooks/工作/周报.md"))
    }

    @Test("CLI 索引放在 ~/Library/Caches/folio-cli/Index/，不碰 Vault 里的任何文件")
    func indexLivesInTheCache() throws {
        let s = try sandbox()
        let before = s.contents(of: s.vault)

        try s.run("note", "list")

        let index = s.contents(of: s.indexDirectory).filter { $0.hasSuffix(".sqlite") }
        #expect(index.count == 1)
        #expect(s.contents(of: s.vault) == before)
    }
}
