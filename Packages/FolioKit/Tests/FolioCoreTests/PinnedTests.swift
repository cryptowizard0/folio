import Foundation
import Testing
import FolioCore

@Suite("Pinned")
struct PinnedTests {
    @Test("Pinned 的 Note 排在列表最前，置顶不改变它的修改时间，也不改动文件")
    func pinnedNotesComeFirstWithoutChangingTheModificationTime() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/旧.md", "旧", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/新.md", "新", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.vault.reconcile()
        let old = NoteID(path: "Notebooks/工作/旧.md")

        try t.vault.setPinned(true, for: old)

        let notes = try t.vault.notes(in: .notebook("工作"))
        #expect(notes.map(\.title) == ["旧", "新"])
        #expect(notes.map(\.isPinned) == [true, false])
        #expect(notes.first?.modified == TestClock.date("2026-11-01 09:00:00"))
        #expect(try t.read("Notebooks/工作/旧.md") == "旧")
        #expect(try t.vault.reconcile().isEmpty)
        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["旧", "新"])
    }

    @Test("在 Folio 里改名或移动后，Note 仍然是 Pinned")
    func aPinFollowsFoliosOwnRenameAndMove() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/读书笔记/书单.md", "y", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/工作/周报.md"))

        let renamed = try t.vault.rename(NoteID(path: "Notebooks/工作/周报.md"), to: "第 49 周周报")
        let moved = try t.vault.move(renamed.id, to: "读书笔记")

        let notes = try t.vault.notes(in: .notebook("读书笔记"))
        #expect(notes.map(\.id) == [moved.id, NoteID(path: "Notebooks/读书笔记/书单.md")])
        #expect(notes.map(\.isPinned) == [true, false])
    }

    @Test("在外部改名的 Note 失去置顶")
    func anExternalRenameLosesThePin() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/工作/周报.md"))

        try FileManager.default.moveItem(at: t.url("Notebooks/工作/周报.md"), to: t.url("Notebooks/工作/月报.md"))
        try t.vault.reconcile()

        #expect(try t.vault.notes(in: .notebook("工作")).map(\.isPinned) == [false])
    }

    @Test("取消置顶后回到按修改时间排列的位置")
    func unpinningPutsTheNoteBackInPlace() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/旧.md", "旧", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/新.md", "新", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.vault.reconcile()
        let old = NoteID(path: "Notebooks/工作/旧.md")
        try t.vault.setPinned(true, for: old)

        try t.vault.setPinned(false, for: old)

        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["新", "旧"])
        #expect(try t.vault.notes(in: .notebook("工作")).allSatisfy { !$0.isPinned })
    }
}
