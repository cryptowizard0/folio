import Foundation
import Testing
import FolioCore

@Suite("Title")
struct TitleTests {
    @Test("改 Title 就是给文件改名，内容不变，列表里换成新 Title")
    func renamingChangesTheFileName() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)
        try t.vault.save("正文", to: note.id)

        let renamed = try t.vault.rename(note.id, to: "周报")

        #expect(renamed.title == "周报")
        #expect(renamed.id.path == "Notebooks/收件箱/周报.md")
        #expect(!t.exists(note.id.path))
        #expect(try t.read("Notebooks/收件箱/周报.md") == "正文")
        #expect(try t.vault.notes(in: .allNotes).map(\.id) == [renamed.id])
    }

    @Test("Title 里的非法字符替换为 -", arguments: [
        ("周报/第一周", "周报-第一周"),
        ("a:b\\c", "a-b-c"),
        ("问号? 星号* 引号\" 尖括号<> 竖线|", "问号- 星号- 引号- 尖括号-- 竖线-"),
        ("两行\n标题", "两行-标题"),
        ("  前后空格  ", "前后空格"),
        (".隐藏", "-隐藏"),
    ])
    func illegalCharactersAreReplaced(input: String, expected: String) throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        let renamed = try t.vault.rename(note.id, to: input)

        #expect(renamed.title == expected)
        #expect(t.exists("Notebooks/收件箱/\(expected).md"))
    }

    @Test("同一 Notebook 内重名时追加数字后缀，包括子文件夹里的同名 Note")
    func duplicateTitlesInTheSameNotebookGetASuffix() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "1")
        try t.write("Notebooks/工作/归档/周报 2.md", "2")
        try t.write("Notebooks/其他/周报 3.md", "other notebook")
        try t.vault.reconcile()
        let note = try t.vault.createNote(in: .notebook("工作"))

        let renamed = try t.vault.rename(note.id, to: "周报")

        #expect(renamed.title == "周报 3")
        #expect(renamed.id.path == "Notebooks/工作/周报 3.md")
    }

    @Test("重名比较不区分大小写（APFS 和 iCloud 都不区分）")
    func duplicateCheckIgnoresCase() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/Weekly.md", "1")
        try t.vault.reconcile()
        let note = try t.vault.createNote(in: .notebook("工作"))

        #expect(try t.vault.rename(note.id, to: "weekly").title == "weekly 2")
    }

    @Test("不同 Notebook 里可以有同名 Note")
    func theSameTitleIsFineInAnotherNotebook() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "1")
        try t.vault.reconcile()
        let note = try t.vault.createNote(in: .allNotes)

        #expect(try t.vault.rename(note.id, to: "周报").title == "周报")
    }

    @Test("改成和原来一样的 Title 什么都不做；只改大小写也能改名")
    func renamingToTheSameTitleKeepsTheNote() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/weekly.md", "正文")
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/weekly.md")

        #expect(try t.vault.rename(id, to: "weekly").id == id)
        let recased = try t.vault.rename(id, to: "Weekly")

        #expect(recased.id.path == "Notebooks/工作/Weekly.md")
        #expect(try t.files(in: "Notebooks/工作") == ["Weekly.md"])
        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["Weekly"])
    }

    @Test("Title 清空或只剩空白时保留原 Title")
    func anEmptyTitleKeepsTheOldOne() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        #expect(try t.vault.rename(note.id, to: "   ").id == note.id)
        #expect(try t.vault.rename(note.id, to: "").id == note.id)
    }

    @Test("改名保留 front matter，子文件夹里的 Note 改名后仍在原子文件夹")
    func renamingKeepsFrontMatterAndSubfolder() throws {
        let t = try TestVault()
        try t.write("Notebooks/读书笔记/2026/书单.md", "---\ntags: [a]\n---\n正文")
        try t.vault.reconcile()

        let renamed = try t.vault.rename(NoteID(path: "Notebooks/读书笔记/2026/书单.md"), to: "年度书单")

        #expect(renamed.id.path == "Notebooks/读书笔记/2026/年度书单.md")
        #expect(renamed.subpath == "2026")
        #expect(try t.read(renamed.id.path) == "---\ntags: [a]\n---\n正文")
    }
}
