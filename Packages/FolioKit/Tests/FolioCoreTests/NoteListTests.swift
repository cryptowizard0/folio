import Foundation
import Testing
import FolioCore

@Suite("Note 列表")
struct NoteListTests {
    @Test("外部子文件夹里的 Note 归属到它所在的一级 Notebook，并标注子路径")
    func notesInSubfoldersBelongToTheirTopLevelNotebook() throws {
        let t = try TestVault()
        try t.write("Notebooks/读书笔记/人类简史 摘录.md", "a", modified: TestClock.date("2026-12-01 10:00:00"))
        try t.write("Notebooks/读书笔记/2026/年度书单.md", "b", modified: TestClock.date("2026-12-02 10:00:00"))
        try t.write("Notebooks/读书笔记/2026/Q1/一月.md", "c", modified: TestClock.date("2026-12-03 10:00:00"))
        try t.vault.reconcile()

        let notes = try t.vault.notes(in: .notebook("读书笔记"))

        #expect(notes.map(\.title) == ["一月", "年度书单", "人类简史 摘录"])
        #expect(notes.map(\.subpath) == ["2026/Q1", "2026", nil])
        #expect(notes.allSatisfy { $0.notebook == "读书笔记" })
    }

    @Test("直接放在 Notebooks 根目录的散落 Note 只出现在 All notes")
    func looseNotesAppearOnlyInAllNotes() throws {
        let t = try TestVault()
        try t.write("Notebooks/散落的笔记.md", "loose", modified: TestClock.date("2026-12-02 10:00:00"))
        try t.write("Notebooks/工作/周报.md", "work", modified: TestClock.date("2026-12-01 10:00:00"))
        try t.vault.reconcile()

        let all = try t.vault.notes(in: .allNotes)

        #expect(all.map(\.title) == ["散落的笔记", "周报"])
        #expect(all.first?.notebook == nil)
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["周报"])
        #expect(try t.vault.notes(in: .notebook("收件箱")).isEmpty)
    }

    @Test("列表显示 Title、摘要和修改时间，按修改时间倒序")
    func notesAreListedNewestFirst() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/旧.md", "旧的内容", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/新.md", "新的内容", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.write("Notebooks/工作/中.md", "中间", modified: TestClock.date("2026-11-15 09:00:00"))
        try t.vault.reconcile()

        let notes = try t.vault.notes(in: .notebook("工作"))

        #expect(notes.map(\.title) == ["新", "中", "旧"])
        #expect(notes.map(\.snippet) == ["新的内容", "中间", "旧的内容"])
        #expect(notes.first?.modified == TestClock.date("2026-12-01 09:00:00"))
    }

    @Test("隐藏文件、隐藏文件夹和非 .md 文件不是 Note")
    func hiddenAndNonMarkdownFilesAreIgnored() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/.dat.nosync904C.md", "temp")
        try t.write("Notebooks/工作/.obsidian/workspace.md", "x")
        try t.write("Notebooks/工作/图片.png", "x")
        try t.write("Notebooks/工作/真的.md", "x")
        try t.write("Attachments/不是笔记.md", "x")
        try t.vault.reconcile()

        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["真的"])
    }

    @Test("按修改时间区间筛选：左闭右开；日期是时钟时区的零点，相对时长从时钟的当前时间向前推算")
    func filtersByModifiedRange() throws {
        let t = try TestVault() // now: 2026-12-04 15:30 in Shanghai
        try t.write("Notebooks/工作/零点.md", "a", modified: TestClock.date("2026-12-01 00:00:00"))
        try t.write("Notebooks/工作/前一秒.md", "b", modified: TestClock.date("2026-11-30 23:59:59"))
        try t.write("Notebooks/工作/三天前.md", "c", modified: TestClock.date("2026-12-01 15:30:00"))
        try t.vault.reconcile()
        let clock = t.clock.vaultClock
        let december = try #require(ModifiedRange.bound("2026-12-01", clock: clock))
        let threeDays = try #require(ModifiedRange.bound("3d", clock: clock))

        let since = try t.vault.notes(in: .allNotes, modified: ModifiedRange(since: december))
        let before = try t.vault.notes(in: .allNotes, modified: ModifiedRange(before: december))
        let recent = try t.vault.notes(in: .allNotes, modified: ModifiedRange(since: threeDays))

        #expect(since.map(\.title) == ["三天前", "零点"])
        #expect(before.map(\.title) == ["前一秒"])
        #expect(recent.map(\.title) == ["三天前"])
        #expect(ModifiedRange.bound("2026-12-32", clock: clock) == nil)
        #expect(ModifiedRange.bound("3y", clock: clock) == nil)
    }
}
