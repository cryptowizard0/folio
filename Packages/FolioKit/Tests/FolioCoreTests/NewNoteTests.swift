import Foundation
import Testing
import FolioCore

@Suite("新建 Note")
struct NewNoteTests {
    @Test("在 All notes 中新建的 Note 放进 Inbox，命名为「无标题 yyyy-MM-dd HH.mm」")
    func newNoteInAllNotesGoesToInboxAsUntitledNote() throws {
        let t = try TestVault()

        let note = try t.vault.createNote(in: .allNotes)

        #expect(note.title == "无标题 2026-12-04 15.30")
        #expect(note.notebook == "收件箱")
        #expect(t.exists("Notebooks/收件箱/无标题 2026-12-04 15.30.md"))
        #expect(try t.vault.notes(in: .allNotes).map(\.id) == [note.id])
        #expect(try t.vault.notes(in: .notebook("收件箱")).map(\.id) == [note.id])
    }

    @Test("在某个 Notebook 中新建的 Note 放在这个 Notebook 里")
    func newNoteInANotebookGoesIntoThatNotebook() throws {
        let t = try TestVault()
        try t.mkdir("Notebooks/工作")

        let note = try t.vault.createNote(in: .notebook("工作"))

        #expect(note.id.path == "Notebooks/工作/无标题 2026-12-04 15.30.md")
        #expect(note.notebook == "工作")
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.id) == [note.id])
        #expect(try t.vault.notes(in: .notebook("收件箱")).isEmpty)
    }

    @Test("同一分钟内新建的第二篇 Untitled note 追加数字后缀；时钟走到下一分钟后用新时间")
    func untitledNotesInTheSameMinuteGetASuffix() throws {
        let t = try TestVault()

        let first = try t.vault.createNote(in: .allNotes)
        let second = try t.vault.createNote(in: .allNotes)
        t.clock.advance(by: 60)
        let third = try t.vault.createNote(in: .allNotes)

        #expect(first.title == "无标题 2026-12-04 15.30")
        #expect(second.title == "无标题 2026-12-04 15.30 2")
        #expect(third.title == "无标题 2026-12-04 15.31")
    }

    @Test("Inbox 在外部被删后，在 All notes 中新建 Note 时自动重建")
    func inboxIsRecreatedWhenNeeded() throws {
        let t = try TestVault()
        try t.remove("Notebooks/收件箱")

        let note = try t.vault.createNote(in: .allNotes)

        #expect(note.id.path == "Notebooks/收件箱/无标题 2026-12-04 15.30.md")
        #expect(t.exists(note.id.path))
    }

    @Test("在不存在的 Notebook 中新建 Note 会报错，不会悄悄建出文件夹")
    func newNoteInAMissingNotebookFails() throws {
        let t = try TestVault()

        #expect(throws: VaultError.notebookNotFound("不存在")) {
            try t.vault.createNote(in: .notebook("不存在"))
        }
        #expect(!t.exists("Notebooks/不存在"))
    }
}
