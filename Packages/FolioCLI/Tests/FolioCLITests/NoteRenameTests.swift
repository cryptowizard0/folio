import Foundation
import Testing

@Suite("folio note rename")
struct NoteRenameTests {
    static let id = "Notebooks/工作/周报.md"
    static let text = "# 周报\n\n本周进展\n"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write(Self.id, Self.text, modified: CLISandbox.date("2026-11-04 09:00"))
        return s
    }

    @Test("改名只改文件名（Title），正文里的 # 标题 不动，修改时间不变")
    func renames() throws {
        let s = try sandbox()

        let r = try s.run("note", "rename", Self.id, "第 45 周周报", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["id"] == "Notebooks/工作/第 45 周周报.md")
        #expect(j["title"] == "第 45 周周报")
        #expect(j["previousId"] == .string(Self.id))
        #expect(j["modified"] == "2026-11-04T09:00:00Z")
        #expect(!s.exists(Self.id))
        #expect(try s.read("Notebooks/工作/第 45 周周报.md") == Self.text)
    }

    @Test("非法字符清理为 -，同 Notebook 重名加数字后缀")
    func titleRules() throws {
        let s = try sandbox()
        try s.write("Notebooks/工作/月报.md", "已有")

        let clash = try s.run("note", "rename", Self.id, "月报", "--json")
        let illegal = try s.run("note", "rename", "Notebooks/工作/月报 2.md", "a/b:c", "--json")

        #expect(try clash.json()["id"] == "Notebooks/工作/月报 2.md")
        #expect(try illegal.json()["title"] == "a-b-c")
        #expect(try s.read("Notebooks/工作/月报.md") == "已有")
    }

    @Test("改名保留 Pinned")
    func keepsPinned() throws {
        let s = try sandbox()
        try s.run("note", "pin", Self.id)

        let r = try s.run("note", "rename", Self.id, "新名字", "--json")
        let list = try s.run("note", "list", "--json").json()

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["pinned"] == true)
        #expect(list["notes"][0]["title"] == "新名字")
        #expect(list["notes"][0]["pinned"] == true)
    }

    @Test("用 --notebook + --title 定位时，唯一的位置参数是新 Title")
    func byNotebookAndTitle() throws {
        let s = try sandbox()

        let r = try s.run("note", "rename", "--notebook", "工作", "--title", "周报", "新名字", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["id"] == "Notebooks/工作/新名字.md")
    }

    @Test("仅 --title 定位遇到多篇同名：ambiguous（退出码 5），什么都不改")
    func byTitleAmbiguous() throws {
        let s = try sandbox()
        try s.write("Notebooks/读书/周报.md", "另一篇")

        let r = try s.run("note", "rename", "--title", "周报", "新名字", "--json")

        #expect(r.exitCode == 5, "\(r)")
        #expect(r.errorCode == "ambiguous")
        #expect(s.exists(Self.id))
        #expect(s.exists("Notebooks/读书/周报.md"))
    }

    @Test("缺新 Title 是参数错误（退出码 2）；Note 不存在是 not_found（退出码 3）")
    func errors() throws {
        let s = try sandbox()

        let missingTitle = try s.run("note", "rename", Self.id, "--json")
        let missingNote = try s.run("note", "rename", "Notebooks/工作/没有.md", "x", "--json")

        #expect(missingTitle.exitCode == 2, "\(missingTitle)")
        #expect(missingTitle.errorCode == "invalid_arguments")
        #expect(missingNote.exitCode == 3, "\(missingNote)")
        #expect(missingNote.errorCode == "not_found")
    }

    @Test("人类可读模式输出新旧 id")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "rename", Self.id, "新名字")

        #expect(r.stdout == "Renamed \(Self.id) → Notebooks/工作/新名字.md\n")
    }
}
