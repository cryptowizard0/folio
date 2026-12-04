import Foundation
import Testing
import FolioCore

@Suite("本地索引")
struct IndexTests {
    @Test("重新打开 Vault 时先用旧索引显示列表；对账后补上 Folio 没运行时的外部新增、修改和删除")
    func reopeningServesTheOldIndexUntilReconciled() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/保留.md", "不变", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/会被修改.md", "旧内容", modified: TestClock.date("2026-11-02 09:00:00"))
        try t.write("Notebooks/工作/会被删除.md", "x", modified: TestClock.date("2026-11-03 09:00:00"))
        try t.vault.reconcile()

        try t.write("Notebooks/工作/会被修改.md", "新内容", modified: TestClock.date("2026-12-04 09:00:00"))
        try t.remove("Notebooks/工作/会被删除.md")
        try t.write("Notebooks/工作/新增.md", "外部新增", modified: TestClock.date("2026-12-03 09:00:00"))
        try t.reopen()

        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["会被删除", "会被修改", "保留"])

        let changes = try t.vault.reconcile()

        #expect(Set(changes) == [
            .noteAdded(NoteID(path: "Notebooks/工作/新增.md")),
            .noteModified(NoteID(path: "Notebooks/工作/会被修改.md")),
            .noteRemoved(NoteID(path: "Notebooks/工作/会被删除.md")),
        ])
        let notes = try t.vault.notes(in: .notebook("工作"))
        #expect(notes.map(\.title) == ["会被修改", "新增", "保留"])
        #expect(notes.first?.snippet == "新内容")
    }

    @Test("没有变化时对账不报告任何事件，Folio 自己的保存也不算外部改动")
    func reconcilingWithoutChangesReportsNothing() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)
        try t.vault.save("正文", to: note.id)
        try t.vault.rename(note.id, to: "周报")

        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("索引文件损坏时删掉重建，数据以文件为准")
    func aCorruptIndexIsRebuiltFromTheFiles() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "正文")
        try t.vault.reconcile()
        try t.reopen() // make sure the index is closed before we damage it
        try Data("this is not a database".utf8).write(to: t.indexURL)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: t.indexURL.path + suffix)
        }

        try t.reopen()
        try t.vault.reconcile()

        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["周报"])
    }
}
