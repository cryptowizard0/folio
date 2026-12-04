import Foundation
import Testing
import FolioCore

@Suite("管理 Notebook")
struct NotebookManagementTests {
    @Test("新建 Notebook：建一个一级文件夹；名字里的 / 等非法字符变成 -，所以不会嵌套；重名加数字后缀")
    func creatingNotebooks() throws {
        let t = try TestVault()

        let work = try t.vault.createNotebook(named: "工作")
        let nested = try t.vault.createNotebook(named: "工作/项目")
        let clash = try t.vault.createNotebook(named: "工作")
        let inboxClash = try t.vault.createNotebook(named: "收件箱")

        #expect(work.name == "工作")
        #expect(nested.name == "工作-项目")
        #expect(clash.name == "工作 2")
        #expect(inboxClash.name == "收件箱 2")
        #expect(t.isDirectory("Notebooks/工作-项目"))
        #expect(!t.exists("Notebooks/工作/项目"))
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱", "工作", "工作 2", "工作-项目", "收件箱 2"])
    }

    @Test("Notebook 改名后，其中的 Note（包括子文件夹里的）跟着改归属，Pinned 保持")
    func renamingANotebookCarriesItsNotes() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "a", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/2026/年度总结.md", "b", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.mkdir("Notebooks/生活")
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/工作/周报.md"))

        let renamed = try t.vault.renameNotebook("工作", to: "生活")

        #expect(renamed.name == "生活 2")
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱", "生活", "生活 2"])
        let notes = try t.vault.notes(in: .notebook("生活 2"))
        #expect(notes.map(\.id.path) == ["Notebooks/生活 2/周报.md", "Notebooks/生活 2/2026/年度总结.md"])
        #expect(notes.map(\.isPinned) == [true, false])
        #expect(notes.last?.subpath == "2026")
        #expect(try t.vault.notes(in: .notebook("工作")).isEmpty)
        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("Inbox 不能改名")
    func inboxCannotBeRenamed() throws {
        let t = try TestVault()

        #expect(throws: VaultError.inboxIsProtected) { try t.vault.renameNotebook("收件箱", to: "别的") }
        #expect(t.isDirectory("Notebooks/收件箱"))
    }
}
