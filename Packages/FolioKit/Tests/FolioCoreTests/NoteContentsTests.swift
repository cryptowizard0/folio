import Foundation
import Testing
import FolioCore

@Suite("读取单篇 Note：元数据、原始全文与 revision")
struct NoteContentsTests {
    @Test("revision 是磁盘原始字节的 SHA-256 十六进制摘要")
    func theRevisionIsTheSHA256OfTheFileBytes() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "hello")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        let contents = try t.vault.contents(of: id)

        #expect(contents.revision == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }

    @Test("原始全文带着 front matter，正文不带；元数据来自磁盘上的文件，不必先对账")
    func contentsComeFromTheFileOnDisk() throws {
        let t = try TestVault()
        let frontMatter = "---\ntags: [读书, 笔记]\n---\n"
        try t.write("Notebooks/读书/2026/人类简史.md", frontMatter + "正文第一行\n第二行",
                    modified: TestClock.date("2026-11-01 09:00:00"))
        let id = NoteID(path: "Notebooks/读书/2026/人类简史.md")
        try t.vault.reconcile()
        try t.vault.setPinned(true, for: id)

        let contents = try t.vault.contents(of: id)

        #expect(contents.rawText == frontMatter + "正文第一行\n第二行")
        #expect(contents.body == "正文第一行\n第二行")
        #expect(contents.note.id == id)
        #expect(contents.note.title == "人类简史")
        #expect(contents.note.notebook == "读书")
        #expect(contents.note.subpath == "2026")
        #expect(contents.note.tags == ["读书", "笔记"])
        #expect(contents.note.modified == TestClock.date("2026-11-01 09:00:00"))
        #expect(contents.note.isPinned)
    }

    @Test("不存在的 Note 报找不到")
    func aMissingNoteIsNotFound() throws {
        let t = try TestVault()
        let id = NoteID(path: "Notebooks/工作/没有.md")

        #expect(throws: VaultError.noteNotFound(id)) { try t.vault.contents(of: id) }
    }

    @Test("iCloud 还没下载的 Note 报未下载，不去读它")
    func aNoteNotDownloadedYetIsReported() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        let id = NoteID(path: "Notebooks/工作/周报.md")
        t.setNotDownloaded(id.path)

        #expect(throws: VaultError.noteNotDownloaded(id)) { try t.vault.contents(of: id) }
    }

    @Test("移动 Note 时改写了相对链接但保留修改时间：revision 照样变化")
    func rebasingLinksChangesTheRevisionEvenThoughTheDateIsKept() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/2026/周报.md", "![图](../../../Attachments/a.png)",
                    modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Attachments/a.png", "png")
        try t.vault.reconcile()
        try t.vault.createNotebook(named: "生活")
        let before = try t.vault.contents(of: NoteID(path: "Notebooks/工作/2026/周报.md"))

        let moved = try t.vault.move(before.note.id, to: "生活")
        let after = try t.vault.contents(of: moved.id)

        #expect(after.body == "![图](../../Attachments/a.png)")
        #expect(after.note.modified == before.note.modified)
        #expect(after.revision != before.revision)
    }
}
