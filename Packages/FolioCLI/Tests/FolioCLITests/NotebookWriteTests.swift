import Foundation
import Testing

@Suite("folio notebook create / rename / delete")
struct NotebookWriteTests {
    // MARK: create

    @Test("notebook create 新建一级 Notebook 并返回最终名称")
    func create() throws {
        let s = try CLISandbox()

        let r = try s.run("notebook", "create", "读书", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["notebook"]["name"] == "读书")
        #expect(try r.json()["notebook"]["isInbox"] == false)
        #expect(s.exists("Notebooks/读书"))
    }

    @Test("notebook create 把非法字符替换为 -，重名时加数字后缀")
    func createSanitizesAndNumbers() throws {
        let s = try CLISandbox()
        try FileManager.default.createDirectory(at: s.url("Notebooks/工作"), withIntermediateDirectories: true)

        let slash = try s.run("notebook", "create", "a/b", "--json")
        let clash = try s.run("notebook", "create", "工作", "--json")

        #expect(try slash.json()["notebook"]["name"] == "a-b", "\(slash)")
        #expect(try clash.json()["notebook"]["name"] == "工作 2", "\(clash)")
        #expect(s.exists("Notebooks/a-b"))
        #expect(s.exists("Notebooks/工作 2"))
    }

    @Test("notebook create 空名称是参数错误（退出码 2），不建目录")
    func createRejectsEmptyName() throws {
        let s = try CLISandbox()

        let r = try s.run("notebook", "create", "  ", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        #expect(s.contents(of: s.url("Notebooks")) == ["收件箱"])
    }

    @Test("人类可读的 notebook create 输出新 Notebook 名称")
    func createHumanReadable() throws {
        let s = try CLISandbox()

        let r = try s.run("notebook", "create", "读书")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("读书"))
    }

    // MARK: rename

    @Test("notebook rename 改名 Notebook，内部 Note 跟着走，Pinned 记录同步更新")
    func rename() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "本周")
        try s.write("Notebooks/工作/2026/计划.md", "计划")
        try s.write(".folio/pins.json", #"["Notebooks/工作/周报.md", "Notebooks/收件箱/想法.md"]"#)

        let r = try s.run("notebook", "rename", "工作", "项目", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["notebook"]["name"] == "项目")
        #expect(try r.json()["from"] == "工作")
        #expect(!s.exists("Notebooks/工作"))
        #expect(try s.read("Notebooks/项目/周报.md") == "本周")
        #expect(s.exists("Notebooks/项目/2026/计划.md"))
        let pins = try JSON(parsing: s.read(".folio/pins.json")).array.compactMap(\.string)
        #expect(Set(pins) == ["Notebooks/项目/周报.md", "Notebooks/收件箱/想法.md"])
        let list = try s.run("note", "list", "--notebook", "项目", "--json")
        #expect(try list.json()["notes"].array.first { $0["title"] == "周报" }?["pinned"] == true, "\(list)")
    }

    @Test("notebook rename 到已有名称时加数字后缀，非法字符替换为 -")
    func renameNumbersAndSanitizes() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "x")
        try s.write("Notebooks/项目/a.md", "x")
        try s.write("Notebooks/杂项/b.md", "x")

        let clash = try s.run("notebook", "rename", "工作", "项目", "--json")
        let slash = try s.run("notebook", "rename", "杂项", "a/b", "--json")

        #expect(try clash.json()["notebook"]["name"] == "项目 2", "\(clash)")
        #expect(s.exists("Notebooks/项目 2/周报.md"))
        #expect(try slash.json()["notebook"]["name"] == "a-b", "\(slash)")
    }

    @Test("notebook rename Inbox 返回 protected（退出码 8），Inbox 原样保留")
    func renameInboxIsProtected() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/收件箱/想法.md", "x")

        let r = try s.run("notebook", "rename", "收件箱", "别的", "--json")

        #expect(r.exitCode == 8, "\(r)")
        #expect(r.errorCode == "protected")
        #expect(r.stdout.isEmpty)
        #expect(s.exists("Notebooks/收件箱/想法.md"))
        #expect(!s.exists("Notebooks/别的"))
    }

    @Test("notebook rename 不存在的 Notebook 报 not_found（退出码 3）；空新名称是参数错误（退出码 2）")
    func renameErrors() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "x")

        let missing = try s.run("notebook", "rename", "没有", "项目", "--json")
        let empty = try s.run("notebook", "rename", "工作", "", "--json")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missing.errorCode == "not_found")
        #expect(empty.exitCode == 2, "\(empty)")
        #expect(s.exists("Notebooks/工作/周报.md"))
    }
}
