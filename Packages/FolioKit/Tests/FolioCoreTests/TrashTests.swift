import Foundation
import Testing
import FolioCore

@Suite("Trash")
struct TrashTests {
    @Test("删除的 Note 进 Trash，记录原路径和删除时间；恢复后回到原位置，内容不变")
    func aDeletedNoteCanBeRestoredToWhereItWas() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "---\ntags: [w]\n---\n正文")
        try t.vault.reconcile()

        let item = try t.vault.delete(NoteID(path: "Notebooks/工作/周报.md"))

        #expect(item.kind == .note)
        #expect(item.name == "周报")
        #expect(item.originalPath == "Notebooks/工作/周报.md")
        #expect(item.deletedAt == t.clock.now)
        #expect(!t.exists("Notebooks/工作/周报.md"))
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
        try t.reopen()
        #expect(try t.vault.trashItems() == [item])
        #expect(try t.vault.reconcile().isEmpty)

        let restored = try t.vault.restore(item.id)

        #expect(restored == "Notebooks/工作/周报.md")
        #expect(try t.read("Notebooks/工作/周报.md") == "---\ntags: [w]\n---\n正文")
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["周报"])
        #expect(try t.vault.trashItems().isEmpty)
    }

    @Test("恢复时原 Notebook 已经不在了就重建它")
    func restoringRecreatesAMissingNotebook() throws {
        let t = try TestVault()
        try t.write("Notebooks/旅行/2025/京都.md", "行程")
        try t.vault.reconcile()
        let item = try t.vault.delete(NoteID(path: "Notebooks/旅行/2025/京都.md"))
        try t.remove("Notebooks/旅行")

        let restored = try t.vault.restore(item.id)

        #expect(restored == "Notebooks/旅行/2025/京都.md")
        #expect(try t.read(restored) == "行程")
        #expect(try t.vault.notebooks().map(\.name).contains("旅行"))
        #expect(try t.vault.notes(in: .notebook("旅行")).map(\.subpath) == ["2025"])
    }

    @Test("恢复时原位置已有同名 Note，恢复出来的加数字后缀")
    func restoringOntoATakenTitleAddsASuffix() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "旧的")
        try t.vault.reconcile()
        let item = try t.vault.delete(NoteID(path: "Notebooks/工作/周报.md"))
        try t.write("Notebooks/工作/周报.md", "新的")
        try t.vault.reconcile()

        let restored = try t.vault.restore(item.id)

        #expect(restored == "Notebooks/工作/周报 2.md")
        #expect(try t.read("Notebooks/工作/周报 2.md") == "旧的")
        #expect(try t.read("Notebooks/工作/周报.md") == "新的")
    }

    @Test("被删除的 Pinned Note 恢复后不再置顶")
    func aRestoredNoteIsNoLongerPinned() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/工作/周报.md"))

        let item = try t.vault.delete(NoteID(path: "Notebooks/工作/周报.md"))
        try t.vault.restore(item.id)

        #expect(try t.vault.notes(in: .allNotes).map(\.isPinned) == [false])
    }

    @Test("删除 Notebook 后，其中的 Note 可以从 Trash 恢复到原位置；同名 Notebook 已存在时加后缀")
    func aDeletedNotebookCanBeRestoredWithItsNotes() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "a")
        try t.write("Notebooks/工作/2026/总结.md", "b")
        try t.vault.reconcile()

        let item = try t.vault.deleteNotebook("工作")

        #expect(item.kind == .notebook)
        #expect(item.name == "工作")
        #expect(item.originalPath == "Notebooks/工作")
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱"])
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
        #expect(try t.vault.reconcile().isEmpty)

        try t.vault.createNotebook(named: "工作")
        let restored = try t.vault.restore(item.id)

        #expect(restored == "Notebooks/工作 2")
        #expect(Set(try t.vault.notes(in: .notebook("工作 2")).map(\.id.path))
                == ["Notebooks/工作 2/周报.md", "Notebooks/工作 2/2026/总结.md"])
        #expect(try t.read("Notebooks/工作 2/2026/总结.md") == "b")
    }

    @Test("Inbox 不能删除")
    func inboxCannotBeDeleted() throws {
        let t = try TestVault()

        #expect(throws: VaultError.inboxIsProtected) { try t.vault.deleteNotebook("收件箱") }
        #expect(t.isDirectory("Notebooks/收件箱"))
        #expect(try t.vault.trashItems().isEmpty)
    }

    @Test("Trash 里超过 30 天的条目在清除过期条目时被永久删除，30 天以内的保留")
    func itemsOlderThanThirtyDaysArePurged() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/很久以前.md", "old")
        try t.write("Notebooks/工作/刚好 30 天.md", "edge")
        try t.write("Notebooks/工作/最近.md", "new")
        try t.vault.reconcile()
        t.clock.set(TestClock.date("2026-11-01 09:00:00"))
        try t.vault.delete(NoteID(path: "Notebooks/工作/很久以前.md"))
        t.clock.set(TestClock.date("2026-11-04 15:30:00"))
        let edge = try t.vault.delete(NoteID(path: "Notebooks/工作/刚好 30 天.md"))
        t.clock.set(TestClock.date("2026-12-01 09:00:00"))
        let recent = try t.vault.delete(NoteID(path: "Notebooks/工作/最近.md"))
        t.clock.set(TestClock.date("2026-12-04 15:30:00"))

        let purged = try t.vault.purgeExpiredTrash()

        #expect(purged.map(\.name) == ["很久以前"])
        #expect(try t.vault.trashItems() == [recent, edge])
        #expect(try t.files(in: ".Trash").filter { $0 != "manifest.json" }.count == 2)
    }

    @Test("一键清空 Trash 后什么都恢复不了，Trash 文件夹里也不剩被删除的文件")
    func emptyingTheTrashDeletesEverything() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "a")
        try t.write("Notebooks/生活/日记.md", "b")
        try t.vault.reconcile()
        let note = try t.vault.delete(NoteID(path: "Notebooks/工作/周报.md"))
        try t.vault.deleteNotebook("生活")

        try t.vault.emptyTrash()

        #expect(try t.vault.trashItems().isEmpty)
        #expect(try t.files(in: ".Trash").filter { $0 != "manifest.json" }.isEmpty)
        #expect(throws: VaultError.trashItemNotFound(note.id)) { try t.vault.restore(note.id) }
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
    }
}
