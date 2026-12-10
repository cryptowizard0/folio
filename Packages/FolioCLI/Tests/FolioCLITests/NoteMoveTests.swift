import Foundation
import Testing

@Suite("folio note move")
struct NoteMoveTests {
    static let id = "Notebooks/工作/有图.md"
    static let link = "../../Attachments/20261204-153012-a1b2.png"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Attachments/20261204-153012-a1b2.png", "png")
        try s.write(Self.id, "看图：![](\(Self.link))\n", modified: CLISandbox.date("2026-11-04 09:00"))
        try FileManager.default.createDirectory(at: s.url("Notebooks/读书"), withIntermediateDirectories: true)
        return s
    }

    @Test("移到另一个 Notebook：文件搬过去，修改时间不变，返回新 id 和 previousId")
    func moves() throws {
        let s = try sandbox()

        let r = try s.run("note", "move", Self.id, "--to", "读书", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["id"] == "Notebooks/读书/有图.md")
        #expect(j["notebook"] == "读书")
        #expect(j["previousId"] == .string(Self.id))
        #expect(j["modified"] == "2026-11-04T09:00:00Z")
        #expect(j["dryRun"] == false)
        #expect(!s.exists(Self.id))
        #expect(s.exists("Notebooks/读书/有图.md"))
    }

    @Test("从 Notebook 子文件夹移出时自动修正正文中 Attachment 的相对路径，修改时间仍不变")
    func rebasesAttachmentLinks() throws {
        let s = try CLISandbox()
        try s.write("Attachments/a.png", "png")
        try s.write("Notebooks/工作/2026/周报.md", "![](../../../Attachments/a.png)\n", modified: CLISandbox.date("2026-11-04 09:00"))
        try FileManager.default.createDirectory(at: s.url("Notebooks/读书"), withIntermediateDirectories: true)

        let r = try s.run("note", "move", "Notebooks/工作/2026/周报.md", "--to", "读书", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read("Notebooks/读书/周报.md") == "![](../../Attachments/a.png)\n")
        #expect(try s.run("note", "get", "Notebooks/读书/周报.md", "--json").json()["modified"] == "2026-11-04T09:00:00Z")
    }

    @Test("目标 Notebook 里重名时自动加数字后缀；Pinned 跟着走")
    func clashAndPinned() throws {
        let s = try sandbox()
        try s.write("Notebooks/读书/有图.md", "已有")
        try s.run("note", "pin", Self.id)

        let r = try s.run("note", "move", Self.id, "--to", "读书", "--json")
        let list = try s.run("note", "list", "--notebook", "读书", "--json").json()

        #expect(try r.json()["id"] == "Notebooks/读书/有图 2.md")
        #expect(try r.json()["pinned"] == true)
        #expect(try s.read("Notebooks/读书/有图.md") == "已有")
        #expect(list["notes"][0]["id"] == "Notebooks/读书/有图 2.md")
        #expect(list["notes"][0]["pinned"] == true)
    }

    @Test("--dry-run 给出移动后的 id（含重名后缀），什么都不搬")
    func dryRun() throws {
        let s = try sandbox()
        try s.write("Notebooks/读书/有图.md", "已有")

        let r = try s.run("note", "move", Self.id, "--to", "读书", "--dry-run", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == true)
        #expect(j["id"] == "Notebooks/读书/有图 2.md")
        #expect(j["previousId"] == .string(Self.id))
        #expect(s.exists(Self.id))
        #expect(!s.exists("Notebooks/读书/有图 2.md"))
    }

    @Test("人类可读的 --dry-run 说明会移到哪里")
    func dryRunHuman() throws {
        let s = try sandbox()

        let r = try s.run("note", "move", Self.id, "--to", "读书", "--dry-run")

        #expect(r.stdout == "Dry run: would move \(Self.id) → Notebooks/读书/有图.md\n")
    }

    @Test("目标 Notebook 不存在：not_found（退出码 3），dry-run 也一样；缺 --to 是参数错误")
    func errors() throws {
        let s = try sandbox()

        let missing = try s.run("note", "move", Self.id, "--to", "没有", "--json")
        let missingDry = try s.run("note", "move", Self.id, "--to", "没有", "--dry-run", "--json")
        let noTarget = try s.run("note", "move", Self.id, "--json")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missingDry.exitCode == 3, "\(missingDry)")
        #expect(noTarget.exitCode == 2, "\(noTarget)")
        #expect(s.exists(Self.id))
        #expect(!s.exists("Notebooks/没有"))
    }

    @Test("--to 是 ..、. 或带 / 的路径：not_found（退出码 3），dry-run 也一样，Note 留在原处")
    func targetCantEscapeTheNotebooksFolder() throws {
        let s = try sandbox()

        for target in ["..", ".", "../..", "工作/2026", ""] {
            let r = try s.run("note", "move", Self.id, "--to", target, "--json")
            let dry = try s.run("note", "move", Self.id, "--to", target, "--dry-run", "--json")

            #expect(r.exitCode == 3, "\(r)")
            #expect(r.errorCode == "not_found")
            #expect(dry.exitCode == 3, "\(dry)")
        }
        #expect(s.exists(Self.id))
        #expect(!s.exists("Notebooks/有图.md"))
        #expect(!s.exists("有图.md"))
    }

    @Test("仅 --title 定位：先对账，能找到外部新建的 Note")
    func byTitle() throws {
        let s = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/工作/外部新建.md", "x")

        let r = try s.run("note", "move", "--title", "外部新建", "--to", "读书", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["id"] == "Notebooks/读书/外部新建.md")
    }
}
