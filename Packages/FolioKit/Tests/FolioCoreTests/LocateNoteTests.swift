import Foundation
import Testing
import FolioCore

@Suite("按 tags 过滤与确定性寻址")
struct LocateNoteTests {
    // MARK: - Tags

    @Test("按 front matter 的 tags 过滤列表：只留带全部指定 tag 的 Note，不区分大小写，仍是 Pinned 在前")
    func listingNotesWithTags() throws {
        let t = try TestVault()
        try t.write("Notebooks/读书/人类简史.md", "---\ntags: [读书, History]\n---\nx", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/读书/未来简史.md", "---\ntags: [读书]\n---\nx", modified: TestClock.date("2026-11-02 09:00:00"))
        try t.write("Notebooks/工作/周报.md", "---\ntags: [history]\n---\nx", modified: TestClock.date("2026-11-03 09:00:00"))
        try t.write("Notebooks/工作/无标签.md", "x")
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: NoteID(path: "Notebooks/读书/人类简史.md"))

        #expect(try t.vault.notes(in: .allNotes, taggedWith: ["history"]).map(\.title) == ["人类简史", "周报"])
        #expect(try t.vault.notes(in: .allNotes, taggedWith: ["读书", "history"]).map(\.title) == ["人类简史"])
        #expect(try t.vault.notes(in: .notebook("读书"), taggedWith: ["读书"]).map(\.title) == ["人类简史", "未来简史"])
        #expect(try t.vault.notes(in: .allNotes, taggedWith: []).count == 4)
    }

    // MARK: - By NoteID

    @Test("按 NoteID 寻址：存在就是它，不存在报找不到")
    func locatingByID() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        let id = NoteID(path: "Notebooks/工作/周报.md")
        let missing = NoteID(path: "Notebooks/工作/没有.md")

        #expect(try t.vault.locate(.id(id)) == id)
        #expect(throws: VaultError.noteNotFound(missing)) { try t.vault.locate(.id(missing)) }
    }

    // MARK: - By Notebook and Title

    @Test("按 Notebook + Title 寻址直接看磁盘：不用先对账，子文件夹里的也能找到，大小写不敏感")
    func locatingByNotebookAndTitleReadsTheDisk() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/工作/2026/Q1 Review.md", "x")

        #expect(try t.vault.locate(.title("周报", notebook: "工作")) == NoteID(path: "Notebooks/工作/周报.md"))
        #expect(try t.vault.locate(.title("q1 review", notebook: "工作")) == NoteID(path: "Notebooks/工作/2026/Q1 Review.md"))
    }

    @Test("按 Notebook + Title 寻址：没有这篇报找不到，没有这个 Notebook 报 Notebook 找不到")
    func locatingByNotebookAndTitleFailures() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")

        #expect(throws: VaultError.titleNotFound("月报", notebook: "工作")) { try t.vault.locate(.title("月报", notebook: "工作")) }
        #expect(throws: VaultError.notebookNotFound("生活")) { try t.vault.locate(.title("周报", notebook: "生活")) }
    }

    @Test("同一 Notebook 的不同子文件夹里有同名 Note（外部工具建的）：报歧义并列出候选")
    func locatingByNotebookAndTitleCanBeAmbiguous() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/工作/2026/周报.md", "x")

        #expect(throws: VaultError.ambiguousTitle("周报", candidates: [
            NoteID(path: "Notebooks/工作/2026/周报.md"), NoteID(path: "Notebooks/工作/周报.md"),
        ])) { try t.vault.locate(.title("周报", notebook: "工作")) }
    }

    // MARK: - By Title only

    @Test("只按 Title 寻址查全库索引：唯一命中返回它，多篇同名报歧义并列出全部候选 NoteID")
    func locatingByTitleAcrossTheVault() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/生活/周报.md", "x")
        try t.write("Notebooks/工作/月报.md", "x")
        try t.vault.reconcile()

        #expect(try t.vault.locate(.title("月报")) == NoteID(path: "Notebooks/工作/月报.md"))
        #expect(throws: VaultError.ambiguousTitle("周报", candidates: [
            NoteID(path: "Notebooks/工作/周报.md"), NoteID(path: "Notebooks/生活/周报.md"),
        ])) { try t.vault.locate(.title("周报")) }
        #expect(throws: VaultError.titleNotFound("年报", notebook: nil)) { try t.vault.locate(.title("年报")) }
    }
}
