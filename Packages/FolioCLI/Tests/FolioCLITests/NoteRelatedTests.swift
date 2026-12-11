import Foundation
import Testing

@Suite("folio note related")
struct NoteRelatedTests {
    private func relatedIDs(_ r: CLIResult) throws -> [String] {
        try r.json()["notes"].array.compactMap { $0["id"].string }
    }

    @Test("只靠两个字的中文词（架构、复盘）相关的 Note 也能找到；毫不相关的 Note 不出现")
    func twoCharacterChineseWords() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构")
        try s.write("Notebooks/读书/心得.md", "架构调整之后，下个月再复盘一次")
        try s.write("Notebooks/生活/菜谱.md", "红烧肉要小火慢炖")

        let r = try s.run("note", "related", "Notebooks/工作/周会.md", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try relatedIDs(r) == ["Notebooks/读书/心得.md"])
        let hit = try r.json()["notes"][0]
        #expect(hit["title"] == "心得")
        #expect(hit["notebook"] == "读书")
        #expect((hit["score"].double ?? 0) > 0)
        #expect(hit["snippets"].array.contains { $0.string?.contains("架构") == true })
    }

    @Test("不包含这篇自己，也不包含 Trash 里的 Note（删除前已被索引的、直接放在 .Trash 里的都不算）")
    func excludesItselfAndTrash() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构")
        try s.write("Notebooks/工作/周会副本.md", "周五团队做了复盘，重点讨论架构")
        try s.write("Notebooks/读书/心得.md", "架构调整之后，下个月再复盘一次")
        try s.write(".Trash/20261101-090000 旧稿/旧稿.md", "架构和复盘的旧稿")
        try s.run("note", "related", "Notebooks/工作/周会.md") // indexes 周会副本
        let deleted = try s.run("note", "delete", "Notebooks/工作/周会副本.md", "--json")
        #expect(deleted.exitCode == 0, "\(deleted)")

        let r = try s.run("note", "related", "Notebooks/工作/周会.md", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try relatedIDs(r) == ["Notebooks/读书/心得.md"])
        #expect(try r.json()["note"]["id"] == "Notebooks/工作/周会.md")
    }

    @Test("按相关度从高到低排列：共享的词越多越靠前")
    func orderedByRelevance() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构和预算")
        try s.write("Notebooks/工作/一个词.md", "预算已经批下来了")
        try s.write("Notebooks/工作/三个词.md", "预算、架构调整之后，下个月再复盘一次")
        try s.write("Notebooks/工作/两个词.md", "架构评审之后要复盘")

        let r = try s.run("note", "related", "Notebooks/工作/周会.md", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try relatedIDs(r) == ["Notebooks/工作/三个词.md", "Notebooks/工作/两个词.md", "Notebooks/工作/一个词.md"])
        let scores = try r.json()["notes"].array.compactMap { $0["score"].double }
        #expect(scores.count == 3 && scores[0] > scores[1] && scores[1] > scores[2], "\(scores)")
    }

    @Test("--limit 只取最相关的前 n 篇；默认最多 10 篇；--limit 0 是参数错误")
    func limit() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构和预算")
        for i in 1...12 { try s.write("Notebooks/杂项/预算\(i).md", "预算第\(i)稿" + String(repeating: "，复盘", count: i % 3)) }

        let all = try s.run("note", "related", "Notebooks/工作/周会.md", "--limit", "100", "--json")
        let limited = try s.run("note", "related", "Notebooks/工作/周会.md", "--limit", "2", "--json")
        let byDefault = try s.run("note", "related", "Notebooks/工作/周会.md", "--json")

        #expect(try relatedIDs(all).count == 12, "\(all)")
        #expect(try relatedIDs(limited) == Array(relatedIDs(all).prefix(2)), "\(limited)")
        #expect(try relatedIDs(byDefault) == Array(relatedIDs(all).prefix(10)), "\(byDefault)")
        #expect(try s.run("note", "related", "Notebooks/工作/周会.md", "--limit", "0", "--json").exitCode == 2)
    }

    @Test("寻址和 note get 一致：--notebook + --title、只用 --title；重名时返回 ambiguous（退出码 5）")
    func addressing() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "这周做了复盘")
        try s.write("Notebooks/个人/周报.md", "个人复盘")
        try s.write("Notebooks/读书/心得.md", "读书复盘")

        let byNotebookAndTitle = try s.run("note", "related", "--notebook", "读书", "--title", "心得", "--json")
        let byTitle = try s.run("note", "related", "--title", "心得", "--json")
        let ambiguous = try s.run("note", "related", "--title", "周报", "--json")

        #expect(byNotebookAndTitle.exitCode == 0, "\(byNotebookAndTitle)")
        #expect(try Set(relatedIDs(byNotebookAndTitle)) == ["Notebooks/工作/周报.md", "Notebooks/个人/周报.md"])
        #expect(try byTitle.json()["note"]["id"] == "Notebooks/读书/心得.md", "\(byTitle)")
        #expect(ambiguous.exitCode == 5, "\(ambiguous)")
        #expect(ambiguous.errorCode == "ambiguous")
        #expect(try ambiguous.errorJSON()["error"]["candidates"].count == 2)
    }

    @Test("词项索引随增量对账更新：外部改写、新增的 Note 在下次运行时生效；CLI 自己的写入 --no-sync 也立即可见")
    func followsChanges() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构")
        try s.write("Notebooks/读书/心得.md", "架构调整之后，下个月再复盘一次")
        try s.run("note", "related", "Notebooks/工作/周会.md")
        try s.write("Notebooks/读书/心得.md", "红烧肉要小火慢炖")
        try s.write("Notebooks/读书/新的.md", "这次复盘很有收获")

        let synced = try s.run("note", "related", "Notebooks/工作/周会.md", "--json")
        try s.run("note", "create", "--notebook", "工作", "--title", "日记", "--body", "架构师的复盘")
        let afterWrite = try s.run("note", "related", "Notebooks/工作/周会.md", "--no-sync", "--json")

        #expect(try relatedIDs(synced) == ["Notebooks/读书/新的.md"], "\(synced)")
        #expect(try Set(relatedIDs(afterWrite)) == ["Notebooks/读书/新的.md", "Notebooks/工作/日记.md"], "\(afterWrite)")
    }

    @Test("找不到这篇 Note 时报 not_found（退出码 3）；人类可读输出列出分数、NoteID 和片段")
    func notFoundAndHumanReadable() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构")
        try s.write("Notebooks/读书/心得.md", "架构调整之后，下个月再复盘一次")

        let missing = try s.run("note", "related", "Notebooks/工作/没有.md", "--json")
        let human = try s.run("note", "related", "Notebooks/工作/周会.md")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missing.errorCode == "not_found")
        #expect(human.exitCode == 0, "\(human)")
        #expect(human.stdout.contains("Notebooks/读书/心得.md"))
        #expect(human.stdout.contains("    架构调整之后，下个月再复盘一次"))
    }
}
