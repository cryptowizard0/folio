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

    @Test("以分隔线开头、中间没有 key: value 的正文不当作 front matter，编辑时完整可见，保存后原样写回")
    func aBodyStartingWithAThematicBreakIsNotFrontMatter() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)
        let text = "---\n第一段：不是 YAML 的普通文字\n\n---\n第二段"

        try t.vault.save(text, to: note.id)

        #expect(try t.vault.body(of: note.id) == text)
        #expect(try t.read(note.id.path) == text)
        #expect(try t.vault.notes(in: .allNotes).first?.snippet == "--- 第一段：不是 YAML 的普通文字 --- 第二段")
    }

    @Test("front matter 的开头必须正好是一行 ---，其中是 key: value 行（可带列表、注释和空行）")
    func frontMatterNeedsYAMLKeys() throws {
        let t = try TestVault()
        let yaml = "---\n# Obsidian 写的\naliases:\n  - 别名\ntags: [a]\n\n---\n正文"
        let indented = " ---\ntags: [a]\n---\n正文"
        try t.write("Notebooks/工作/有.md", yaml)
        try t.write("Notebooks/工作/缩进.md", indented)
        try t.vault.reconcile()

        #expect(try t.vault.body(of: NoteID(path: "Notebooks/工作/有.md")) == "正文")
        #expect(try t.vault.body(of: NoteID(path: "Notebooks/工作/缩进.md")) == indented)
    }

    @Test("front matter 里只读 tags：行内数组、YAML 列表、逗号或空格分隔的写法都读进索引，其余字段不读，文件不改")
    func tagsAreReadFromFrontMatter() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/数组.md", "---\ntitle: x\ntags: [读书, \"笔记\", '#摘录']\n---\n正文")
        try t.write("Notebooks/工作/列表.md", "---\ntags:\n  - 读书\n  - \"#笔记\"\naliases: [别名]\n---\n正文")
        try t.write("Notebooks/工作/单行.md", "---\ntags: 读书, 笔记 摘录\n---\n正文")
        try t.write("Notebooks/工作/单个.md", "---\ntag: 读书\n---\n正文")
        try t.write("Notebooks/工作/没有.md", "正文")
        try t.vault.reconcile()

        let tags = Dictionary(uniqueKeysWithValues: try t.vault.notes(in: .allNotes).map { ($0.title, $0.tags) })
        #expect(tags == ["数组": ["读书", "笔记", "摘录"], "列表": ["读书", "笔记"], "单行": ["读书", "笔记", "摘录"],
                         "单个": ["读书"], "没有": []])

        let saved = try t.vault.save("新正文", to: NoteID(path: "Notebooks/工作/数组.md"))
        #expect(saved.tags == ["读书", "笔记", "摘录"])
        #expect(try t.read("Notebooks/工作/数组.md") == "---\ntitle: x\ntags: [读书, \"笔记\", '#摘录']\n---\n新正文")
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
