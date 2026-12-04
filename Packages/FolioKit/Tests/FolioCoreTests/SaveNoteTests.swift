import Foundation
import Testing
import FolioCore

@Suite("保存 Note")
struct SaveNoteTests {
    @Test("保存后正文写回 .md 文件，列表里的摘要和修改时间随之更新")
    func savingWritesTheBodyToTheFile() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        let saved = try t.vault.save("第一行\n\n第二行   有空格", to: note.id)

        #expect(try t.read(note.id.path) == "第一行\n\n第二行   有空格")
        #expect(try t.vault.body(of: note.id) == "第一行\n\n第二行   有空格")
        let listed = try #require(try t.vault.notes(in: .allNotes).first)
        #expect(listed.snippet == "第一行 第二行 有空格")
        #expect(listed.modified == saved.modified)
    }

    @Test("Folio 从不写入 front matter：新 Note 保存后文件内容就是正文")
    func folioNeverWritesFrontMatter() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        try t.vault.save("# 标题\n正文", to: note.id)

        #expect(try t.read(note.id.path) == "# 标题\n正文")
    }

    @Test("已有的 front matter 原样保留：编辑时只看到正文，保存时 front matter 一字不改")
    func existingFrontMatterIsKeptVerbatim() throws {
        let t = try TestVault()
        let frontMatter = "---\ntitle: 不是 Title\ntags: [读书, \"笔记\"]\nunknown:   保留   \ncreated: 2024-01-01\n---\n"
        try t.write("Notebooks/读书笔记/人类简史.md", frontMatter + "旧正文")
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/读书笔记/人类简史.md")

        #expect(try t.vault.body(of: id) == "旧正文")
        #expect(try t.vault.notes(in: .allNotes).first?.snippet == "旧正文")

        try t.vault.save("新正文", to: id)

        #expect(try t.read(id.path) == frontMatter + "新正文")
    }

    @Test("保存时以磁盘上当前的 front matter 为准（外部工具刚改过也不会被覆盖）")
    func savingKeepsTheFrontMatterCurrentlyOnDisk() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "---\ntags: [a]\n---\n正文")
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        _ = try t.vault.body(of: id)
        try t.write(id.path, "---\ntags: [a, b]\n---\n正文")

        try t.vault.save("改过的正文", to: id)

        #expect(try t.read(id.path) == "---\ntags: [a, b]\n---\n改过的正文")
    }

    @Test("正文里的一级标题不影响 Title")
    func aHeadingInTheBodyDoesNotChangeTheTitle() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        let saved = try t.vault.save("# 完全不同的标题\n正文", to: note.id)

        #expect(saved.title == "无标题 2026-12-04 15.30")
        #expect(saved.id == note.id)
        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["无标题 2026-12-04 15.30"])
    }

    @Test("读取或保存不存在的 Note 会报 noteNotFound")
    func missingNotesAreReported() throws {
        let t = try TestVault()
        let id = NoteID(path: "Notebooks/收件箱/没有.md")

        #expect(throws: VaultError.noteNotFound(id)) { try t.vault.body(of: id) }
        #expect(throws: VaultError.noteNotFound(id)) { try t.vault.save("x", to: id) }
        #expect(!t.exists(id.path))
    }
}
