import Foundation
import Testing
import FolioCore

@Suite("不经编辑器写 Note：一步新建、全量写入、追加、替换与 revision 校验")
struct EditNoteTests {
    // MARK: - Creating

    @Test("一步新建带 Title 和正文的 Note，返回它的 id、Title 和 revision")
    func creatingANoteWithTitleAndBody() throws {
        let t = try TestVault()
        try t.vault.createNotebook(named: "工作")

        let created = try t.vault.createNote(in: .notebook("工作"), title: "周报", body: "本周进展")

        #expect(created.note.id == NoteID(path: "Notebooks/工作/周报.md"))
        #expect(created.note.title == "周报")
        #expect(try t.read("Notebooks/工作/周报.md") == "本周进展")
        #expect(created.revision == (try t.vault.contents(of: created.note.id)).revision)
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.snippet) == ["本周进展"])
    }

    @Test("新建时 Title 重名加数字后缀，非法字符变 -；从 All notes 新建放进 Inbox")
    func creatingFollowsTheTitleRules() throws {
        let t = try TestVault()
        try t.write("Notebooks/收件箱/周报.md", "旧")

        let second = try t.vault.createNote(in: .allNotes, title: "周报", body: "新")
        let sanitized = try t.vault.createNote(in: .allNotes, title: "a/b", body: "")

        #expect(second.note.id == NoteID(path: "Notebooks/收件箱/周报 2.md"))
        #expect(sanitized.note.title == "a-b")
        #expect(try t.read("Notebooks/收件箱/周报.md") == "旧")
    }

    @Test("新建时正文以 front matter 开头：拒绝，什么都不写")
    func creatingRejectsFrontMatter() throws {
        let t = try TestVault()

        #expect(throws: VaultError.bodyHasFrontMatter) {
            try t.vault.createNote(in: .allNotes, title: "周报", body: "---\ntags: [a]\n---\n正文")
        }
        #expect(try t.files(in: "Notebooks/收件箱").isEmpty)
    }

    // MARK: - Writing the whole body

    @Test("全量写入替换正文，原样保留磁盘上的 front matter，返回新的 revision")
    func writingKeepsTheFrontMatterOnDisk() throws {
        let t = try TestVault()
        let frontMatter = "---\ntags: [读书]\nsource: 外部工具\n---\n"
        try t.write("Notebooks/读书/人类简史.md", frontMatter + "旧正文")
        let id = NoteID(path: "Notebooks/读书/人类简史.md")

        let written = try t.vault.edit(id, .write("新正文"))

        #expect(try t.read(id.path) == frontMatter + "新正文")
        #expect(written.body == "新正文")
        #expect(written.revision == (try t.vault.contents(of: id)).revision)
        #expect(try t.vault.notes(in: .allNotes).first?.snippet == "新正文")
    }

    @Test("带上读到的 revision 写入：一致就写，返回的 revision 可以接着用")
    func writingWithTheCurrentRevisionSucceeds() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "v1")
        let id = NoteID(path: "Notebooks/工作/周报.md")
        let read = try t.vault.contents(of: id)

        let second = try t.vault.edit(id, .write("v2"), expectedRevision: read.revision)
        try t.vault.edit(id, .write("v3"), expectedRevision: second.revision)

        #expect(try t.read(id.path) == "v3")
    }

    @Test("读完之后文件被别人改过（哪怕修改时间没变）：报 revision 不一致，不写")
    func writingWithAStaleRevisionFails() throws {
        let t = try TestVault()
        let date = TestClock.date("2026-11-01 09:00:00")
        try t.write("Notebooks/工作/周报.md", "v1", modified: date)
        let id = NoteID(path: "Notebooks/工作/周报.md")
        let read = try t.vault.contents(of: id)
        try t.write(id.path, "用户改的", modified: date)
        let actual = try t.vault.contents(of: id).revision

        #expect(throws: VaultError.revisionMismatch(id, expected: read.revision, actual: actual)) {
            try t.vault.edit(id, .write("Agent 写的"), expectedRevision: read.revision)
        }
        #expect(throws: VaultError.revisionMismatch(id, expected: read.revision, actual: actual)) {
            try t.vault.edit(id, .append("追加"), expectedRevision: read.revision)
        }
        #expect(throws: VaultError.revisionMismatch(id, expected: read.revision, actual: actual)) {
            try t.vault.edit(id, .replace("用户", with: "Agent", all: false), expectedRevision: read.revision)
        }
        #expect(try t.read(id.path) == "用户改的")
    }

    @Test("索引落后于磁盘（外部改动还没对账）时写入：不生成 Conflict copy，追加的内容接在外部改动之后")
    func writingOverAnUnreconciledExternalEditMakesNoConflictCopy() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/日志.md", "第一条\n", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/日志.md")
        try t.write(id.path, "第一条\n用户在 Folio 里加的\n", modified: TestClock.date("2026-12-04 09:00:00"))

        try t.vault.edit(id, .append("Agent 加的\n"))
        try t.vault.edit(t.vault.createNote(in: .notebook("工作"), title: "另一篇", body: "x").note.id, .write("全量\n"))

        #expect(try t.files(in: "Notebooks/工作") == ["另一篇.md", "日志.md"])
        #expect(try t.read(id.path) == "第一条\n用户在 Folio 里加的\nAgent 加的\n")
        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("写入的正文以 front matter 开头：拒绝，文件不变")
    func writingRejectsFrontMatter() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "正文")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        #expect(throws: VaultError.bodyHasFrontMatter) { try t.vault.edit(id, .write("---\ntitle: x\n---\n正文")) }
        #expect(try t.read(id.path) == "正文")
    }

    @Test("正文以分隔线 --- 开头但不像 YAML：照常写入")
    func aLeadingThematicBreakIsNotFrontMatter() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        try t.vault.edit(id, .write("---\n正文\n---\n"))

        #expect(try t.read(id.path) == "---\n正文\n---\n")
    }

    @Test("写不存在的 Note 报找不到，也不会建出文件")
    func writingAMissingNoteFails() throws {
        let t = try TestVault()
        let id = NoteID(path: "Notebooks/工作/没有.md")

        #expect(throws: VaultError.noteNotFound(id)) { try t.vault.edit(id, .write("x")) }
        #expect(!t.exists(id.path))
    }

    // MARK: - Appending

    @Test("append 把文字原样接在正文末尾，front matter 不动")
    func appendingAddsToTheEnd() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/日志.md", "---\ntags: [log]\n---\n- 早上\n")
        let id = NoteID(path: "Notebooks/工作/日志.md")

        let appended = try t.vault.edit(id, .append("- 下午\n"))

        #expect(try t.read(id.path) == "---\ntags: [log]\n---\n- 早上\n- 下午\n")
        #expect(appended.body == "- 早上\n- 下午\n")
    }

    @Test("给空 Note 追加一段 front matter：拒绝")
    func appendingFrontMatterToAnEmptyNoteIsRejected() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/空.md", "")
        let id = NoteID(path: "Notebooks/工作/空.md")

        #expect(throws: VaultError.bodyHasFrontMatter) { try t.vault.edit(id, .append("---\ntags: [a]\n---\n")) }
        #expect(try t.read(id.path) == "")
    }

    // MARK: - Replacing

    @Test("replace 替换正文中唯一的一处")
    func replacingAUniqueMatch() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "进度：50%\n风险：无")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        try t.vault.edit(id, .replace("50%", with: "80%", all: false))

        #expect(try t.read(id.path) == "进度：80%\n风险：无")
    }

    @Test("replace 的原文一处都没有：报找不到，文件不变")
    func replacingNothingFails() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "进度：50%")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        #expect(throws: VaultError.replaceTextNotFound) { try t.vault.edit(id, .replace("90%", with: "x", all: false)) }
        #expect(throws: VaultError.replaceTextNotFound) { try t.vault.edit(id, .replace("", with: "x", all: false)) }
        #expect(try t.read(id.path) == "进度：50%")
    }

    @Test("replace 的原文出现多处：默认报不唯一（带出现次数），文件不变；显式 all 才全部替换")
    func replacingSeveralMatches() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "TODO a\nTODO b\nTODO c")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        #expect(throws: VaultError.replaceTextNotUnique(occurrences: 3)) {
            try t.vault.edit(id, .replace("TODO", with: "DONE", all: false))
        }
        #expect(try t.read(id.path) == "TODO a\nTODO b\nTODO c")

        try t.vault.edit(id, .replace("TODO", with: "DONE", all: true))

        #expect(try t.read(id.path) == "DONE a\nDONE b\nDONE c")
    }

    @Test("replace 只看正文：front matter 里的同样文字不算、也不改")
    func replacingLeavesTheFrontMatterAlone() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "---\nstatus: draft\n---\ndraft 正文")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        try t.vault.edit(id, .replace("draft", with: "终稿", all: false))

        #expect(try t.read(id.path) == "---\nstatus: draft\n---\n终稿 正文")
    }

    // MARK: - Line append and dry run (NoteEdit)

    @Test("appendLine 让追加的文字单独起一行并以换行结尾，不管正文末尾有没有换行")
    func appendingALine() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/甲.md", "- 早上")
        try t.write("Notebooks/工作/乙.md", "- 早上\n")
        try t.write("Notebooks/工作/空.md", "")

        try t.vault.edit(NoteID(path: "Notebooks/工作/甲.md"), .appendLine("- 下午"))
        try t.vault.edit(NoteID(path: "Notebooks/工作/乙.md"), .appendLine("- 下午\n"))
        try t.vault.edit(NoteID(path: "Notebooks/工作/空.md"), .appendLine("- 下午"))

        #expect(try t.read("Notebooks/工作/甲.md") == "- 早上\n- 下午\n")
        #expect(try t.read("Notebooks/工作/乙.md") == "- 早上\n- 下午\n")
        #expect(try t.read("Notebooks/工作/空.md") == "- 下午\n")
    }

    @Test("dryRun 返回编辑后的正文和 revision，但不写盘、不动修改时间")
    func dryRunWritesNothing() throws {
        let t = try TestVault()
        let date = TestClock.date("2026-11-01 09:00:00")
        try t.write("Notebooks/工作/周报.md", "---\ntags: [a]\n---\n进度：50%", modified: date)
        let id = NoteID(path: "Notebooks/工作/周报.md")

        let preview = try t.vault.edit(id, .replace("50%", with: "80%", all: false), dryRun: true)

        #expect(preview.body == "进度：80%")
        #expect(preview.rawText == "---\ntags: [a]\n---\n进度：80%")
        #expect(try t.read(id.path) == "---\ntags: [a]\n---\n进度：50%")
        #expect(try t.vault.contents(of: id).note.modified == date)
        let written = try t.vault.edit(id, .replace("50%", with: "80%", all: false))
        #expect(preview.revision == written.revision)
    }

    @Test("dryRun 照样检查 revision、front matter 和替换原文，失败时报同样的错")
    func dryRunReportsTheSameErrors() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "TODO a\nTODO b")
        let id = NoteID(path: "Notebooks/工作/周报.md")
        let actual = try t.vault.contents(of: id).revision

        #expect(throws: VaultError.revisionMismatch(id, expected: "stale", actual: actual)) {
            try t.vault.edit(id, .write("x"), expectedRevision: "stale", dryRun: true)
        }
        #expect(throws: VaultError.replaceTextNotUnique(occurrences: 2)) {
            try t.vault.edit(id, .replace("TODO", with: "DONE", all: false), dryRun: true)
        }
        #expect(throws: VaultError.bodyHasFrontMatter) {
            try t.vault.edit(id, .write("---\ntags: [a]\n---\n"), dryRun: true)
        }
    }
}
