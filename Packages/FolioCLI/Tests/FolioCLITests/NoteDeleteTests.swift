import Foundation
import Testing

@Suite("folio note delete")
struct NoteDeleteTests {
    static let id = "Notebooks/工作/有图.md"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Attachments/a.png", "png")
        try s.write(Self.id, "![](../../Attachments/a.png)\n")
        return s
    }

    @Test("把 Note 移入 Trash：返回 Trash 条目，Note 从列表中消失，引用的 Attachment 保留")
    func movesToTrash() throws {
        let s = try sandbox()
        try s.run("note", "list")

        let r = try s.run("note", "delete", Self.id, "--json")
        let list = try s.run("note", "list", "--no-sync", "--json").json()
        let trash = try s.run("trash", "list", "--json").json()

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == false)
        #expect(j["note"]["id"] == .string(Self.id))
        #expect(j["trashItem"]["kind"] == "note")
        #expect(j["trashItem"]["originalPath"] == .string(Self.id))
        #expect(trash["items"][0]["id"] == j["trashItem"]["id"])
        #expect(!s.exists(Self.id))
        #expect(s.exists("Attachments/a.png"))
        #expect(list["notes"].array.isEmpty)
    }

    @Test("--dry-run 只说明会把哪篇 Note 移入 Trash，什么都不动")
    func dryRun() throws {
        let s = try sandbox()

        let r = try s.run("note", "delete", Self.id, "--dry-run", "--json")
        let human = try s.run("note", "delete", Self.id, "--dry-run")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == true)
        #expect(j["note"]["id"] == .string(Self.id))
        #expect(j["trashItem"] == .null)
        #expect(human.stdout == "Dry run: would move \(Self.id) to the Trash\n")
        #expect(s.exists(Self.id))
        #expect(s.contents(of: s.url(".Trash")).isEmpty)
    }

    @Test("删除 Pinned 的 Note 会去掉它的置顶")
    func dropsPin() throws {
        let s = try sandbox()
        try s.run("note", "pin", Self.id)

        try s.run("note", "delete", Self.id)

        #expect(try !s.read(".folio/pins.json").contains("有图"))
    }

    @Test("人类可读模式给出 Trash 条目 id，便于恢复")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "delete", Self.id)

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.hasPrefix("Moved \(Self.id) to the Trash as '"))
        #expect(r.stdout.contains("folio trash restore"))
    }

    @Test("Note 不存在：not_found（退出码 3），dry-run 也一样；仅 --title 遇到多篇同名：ambiguous（退出码 5）")
    func errors() throws {
        let s = try sandbox()
        try s.write("Notebooks/读书/有图.md", "另一篇")

        let missing = try s.run("note", "delete", "Notebooks/工作/没有.md", "--json")
        let missingDry = try s.run("note", "delete", "Notebooks/工作/没有.md", "--dry-run", "--json")
        let ambiguous = try s.run("note", "delete", "--title", "有图", "--json")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missingDry.exitCode == 3, "\(missingDry)")
        #expect(ambiguous.exitCode == 5, "\(ambiguous)")
        #expect(s.exists(Self.id))
        #expect(s.exists("Notebooks/读书/有图.md"))
    }
}
