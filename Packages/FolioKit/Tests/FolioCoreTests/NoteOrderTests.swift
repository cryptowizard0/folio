import Foundation
import Testing
import FolioCore

@Suite("列表排序")
struct NoteOrderTests {
    @Test("按 Title 排序时中文按拼音、数字按数值；Pinned 的 Note 仍然在最前")
    func sortingByTitleKeepsPinnedNotesFirst() throws {
        let t = try TestVault()
        for (title, day) in [("张三", "01"), ("阿里", "02"), ("工作计划", "03"), ("10 月", "04"), ("9 月", "05"), ("Zebra", "06")] {
            try t.write("Notebooks/工作/\(title).md", title, modified: TestClock.date("2026-11-\(day) 09:00:00"))
        }
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/工作/张三.md"))

        let byTitle = try t.vault.notes(in: .notebook("工作"), sortedBy: .title)
        let byModified = try t.vault.notes(in: .notebook("工作"), sortedBy: .modified)

        #expect(byTitle.map(\.title) == ["张三", "9 月", "10 月", "阿里", "工作计划", "Zebra"])
        #expect(byModified.map(\.title) == ["张三", "Zebra", "9 月", "10 月", "工作计划", "阿里"])
    }
}
