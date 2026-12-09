import Foundation
import Testing

@Suite("folio trash restore / empty")
struct TrashWriteTests {
    /// A deleted Note in the Trash, as Folio.app (or `folio note delete`) leaves it: the file under
    /// `.Trash/<id>/` and an entry in the manifest.
    private func trashNote(_ s: CLISandbox, id: String, originalPath: String, text: String) throws {
        try s.write(".Trash/\(id)/\((originalPath as NSString).lastPathComponent)", text)
        let manifest = s.exists(".Trash/manifest.json") ? try s.read(".Trash/manifest.json") : #"{"version": 1, "items": []}"#
        let entry = #"{"id": "\#(id)", "kind": "note", "originalPath": "\#(originalPath)", "deletedAt": "2026-11-01T09:00:00Z"}"#
        let items = manifest.replacingOccurrences(of: #""items": ["#, with: #""items": [\#(entry)"#)
            .replacingOccurrences(of: "}{", with: "},{")
        try s.write(".Trash/manifest.json", items)
    }

    // MARK: restore

    @Test("trash restore 把 Note 放回原位置；原 Notebook 已不存在时自动重建")
    func restoreNoteRecreatesNotebook() throws {
        let s = try CLISandbox()
        try trashNote(s, id: "20261101-090000 周报", originalPath: "Notebooks/工作/周报.md", text: "本周")

        let r = try s.run("trash", "restore", "20261101-090000 周报", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["restoredTo"] == "Notebooks/工作/周报.md")
        #expect(try r.json()["item"]["kind"] == "note")
        #expect(try s.read("Notebooks/工作/周报.md") == "本周")
        #expect(!s.exists(".Trash/20261101-090000 周报"))
        #expect(try s.run("trash", "list", "--json").json()["items"].count == 0)
        let search = try s.run("search", "本周", "--no-sync", "--json")
        #expect(try search.json()["notes"].array.map { $0["id"].string } == ["Notebooks/工作/周报.md"], "\(search)")
    }

    @Test("trash restore 时原位置已有同名 Note，恢复的 Note 加数字后缀")
    func restoreNoteNumbersOnClash() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "新的")
        try trashNote(s, id: "20261101-090000 周报", originalPath: "Notebooks/工作/周报.md", text: "旧的")

        let r = try s.run("trash", "restore", "20261101-090000 周报", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["restoredTo"] == "Notebooks/工作/周报 2.md")
        #expect(try s.read("Notebooks/工作/周报.md") == "新的")
        #expect(try s.read("Notebooks/工作/周报 2.md") == "旧的")
    }

    @Test("trash restore 把删除的 Notebook 连同其中的 Note 一起恢复")
    func restoreNotebook() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "本周")
        try s.write("Notebooks/工作/2026/计划.md", "计划")
        let deleted = try s.run("notebook", "delete", "工作", "--json")
        let trashID = try #require(try deleted.json()["trashItem"]["id"].string, "\(deleted)")

        let r = try s.run("trash", "restore", trashID, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["restoredTo"] == "Notebooks/工作")
        #expect(try s.read("Notebooks/工作/周报.md") == "本周")
        #expect(s.exists("Notebooks/工作/2026/计划.md"))
        let list = try s.run("note", "list", "--notebook", "工作", "--no-sync", "--json")
        #expect(try list.json()["notes"].count == 2, "\(list)")
    }

    @Test("人类可读的 trash restore 输出恢复到的路径")
    func restoreHumanReadable() throws {
        let s = try CLISandbox()
        try trashNote(s, id: "20261101-090000 周报", originalPath: "Notebooks/工作/周报.md", text: "本周")

        let r = try s.run("trash", "restore", "20261101-090000 周报")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("Notebooks/工作/周报.md"))
    }

    @Test("trash restore 不存在的 trashId 报 not_found（退出码 3）")
    func restoreUnknown() throws {
        let s = try CLISandbox()

        let r = try s.run("trash", "restore", "20261101-090000 没有", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
    }

    // MARK: empty

    /// Two items in the Trash: a deleted Note and a deleted Notebook.
    private func sandboxWithTrash() throws -> CLISandbox {
        let s = try CLISandbox()
        try trashNote(s, id: "20261101-090000 周报", originalPath: "Notebooks/工作/周报.md", text: "本周")
        try s.write("Notebooks/旧项目/a.md", "x")
        try s.run("notebook", "delete", "旧项目")
        return s
    }

    @Test("trash empty 未传 --confirm 时拒绝清空：invalid_arguments（退出码 2）并提示 --confirm / --dry-run")
    func emptyRequiresConfirm() throws {
        let s = try sandboxWithTrash()

        let r = try s.run("trash", "empty", "--json")
        let human = try s.run("trash", "empty")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        let hint = try #require(try r.errorJSON()["error"]["hint"].string)
        #expect(hint.contains("--confirm"))
        #expect(hint.contains("--dry-run"))
        #expect(r.stdout.isEmpty)
        #expect(human.exitCode == 2)
        #expect(human.stderr.contains("--confirm"), "\(human)")
        #expect(try s.run("trash", "list", "--json").json()["items"].count == 2)
        #expect(s.exists(".Trash/20261101-090000 周报/周报.md"))
    }

    @Test("trash empty --dry-run 列出将被永久删除的条目，不删除任何东西（无需 --confirm）")
    func emptyDryRun() throws {
        let s = try sandboxWithTrash()
        let before = s.contents(of: s.vault)

        let r = try s.run("trash", "empty", "--dry-run", "--json")
        let human = try s.run("trash", "empty", "--dry-run")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == true)
        #expect(Set(j["items"].array.compactMap { $0["name"].string }) == ["周报", "旧项目"])
        #expect(human.exitCode == 0, "\(human)")
        #expect(human.stdout.contains("20261101-090000 周报"))
        #expect(s.contents(of: s.vault) == before)
    }

    @Test("trash empty --confirm 永久清空 Trash 并列出删除的条目")
    func emptyConfirmed() throws {
        let s = try sandboxWithTrash()

        let r = try s.run("trash", "empty", "--confirm", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == false)
        #expect(j["items"].count == 2)
        #expect(try s.run("trash", "list", "--json").json()["items"].count == 0)
        #expect(s.contents(of: s.url(".Trash")).allSatisfy { $0 == "manifest.json" })
        #expect(!s.exists(".Trash/20261101-090000 周报"))
    }

    @Test("trash empty --confirm 对空 Trash 也成功，条目列表为空")
    func emptyWhenEmpty() throws {
        let s = try CLISandbox()

        let r = try s.run("trash", "empty", "--confirm", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["items"].count == 0)
    }
}
