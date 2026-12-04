import Foundation
import Testing
import FolioCore

@Suite("外部改动与 Conflict copy")
struct ReconcileTests {
    // MARK: - External adds, deletes and renames

    @Test("外部新增的 Note：对账给出的路径后出现在列表里")
    func anExternallyAddedNoteAppearsAfterReconcilingItsPath() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "外部新增")

        let changes = try t.vault.reconcile(.paths(["Notebooks/工作/周报.md"]))

        #expect(changes == [.noteAdded(NoteID(path: "Notebooks/工作/周报.md"))])
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["周报"])
    }

    @Test("外部删除的 Note：对账后从列表里消失")
    func anExternallyDeletedNoteDisappears() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.vault.reconcile()
        try t.remove("Notebooks/工作/周报.md")

        let changes = try t.vault.reconcile(.paths(["Notebooks/工作/周报.md"]))

        #expect(changes == [.noteRemoved(NoteID(path: "Notebooks/工作/周报.md"))])
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
    }

    @Test("外部改名的 Note（watcher 报告新旧两个路径）：旧的消失，新的出现，内容不变")
    func anExternallyRenamedNoteMovesInTheList() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "本周进展")
        try t.vault.reconcile()
        try FileManager.default.moveItem(at: t.url("Notebooks/工作/周报.md"), to: t.url("Notebooks/工作/月报.md"))

        let changes = try t.vault.reconcile(.paths(["Notebooks/工作/周报.md", "Notebooks/工作/月报.md"]))

        #expect(Set(changes) == [
            .noteRemoved(NoteID(path: "Notebooks/工作/周报.md")),
            .noteAdded(NoteID(path: "Notebooks/工作/月报.md")),
        ])
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title) == ["月报"])
        #expect(try t.vault.body(of: NoteID(path: "Notebooks/工作/月报.md")) == "本周进展")
    }

    @Test("外部新建、改名、删除的 Notebook：侧边栏和列表随之更新，子文件夹里的 Note 一起跟着走")
    func externallyChangedNotebooksShowUpInTheSidebar() throws {
        let t = try TestVault()
        try t.write("Notebooks/旧名/周报.md", "x")
        try t.write("Notebooks/旧名/2026/年度总结.md", "y")
        try t.vault.reconcile(.paths(["Notebooks/旧名"]))
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱", "旧名"])
        #expect(try t.vault.notes(in: .notebook("旧名")).count == 2)

        try FileManager.default.moveItem(at: t.url("Notebooks/旧名"), to: t.url("Notebooks/新名"))
        let changes = try t.vault.reconcile(.paths(["Notebooks/旧名", "Notebooks/新名"]))

        #expect(Set(changes) == [
            .noteRemoved(NoteID(path: "Notebooks/旧名/周报.md")),
            .noteRemoved(NoteID(path: "Notebooks/旧名/2026/年度总结.md")),
            .noteAdded(NoteID(path: "Notebooks/新名/周报.md")),
            .noteAdded(NoteID(path: "Notebooks/新名/2026/年度总结.md")),
        ])
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱", "新名"])
        #expect(try t.vault.notes(in: .notebook("新名")).map(\.subpath).contains("2026"))
        #expect(try t.vault.notes(in: .notebook("旧名")).isEmpty)

        try t.remove("Notebooks/新名")
        try t.vault.reconcile(.paths(["Notebooks/新名"]))

        #expect(try t.vault.notebooks().map(\.name) == ["收件箱"])
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
    }

    @Test("Inbox 在外部被删：其中的 Note 从列表消失，Inbox 仍然列出，下次新建时重建")
    func anExternallyDeletedInboxIsRebuiltOnDemand() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)
        try t.remove("Notebooks/收件箱")

        let changes = try t.vault.reconcile(.paths(["Notebooks/收件箱"]))

        #expect(changes == [.noteRemoved(note.id)])
        #expect(try t.vault.notebooks().map(\.name) == ["收件箱"])
        let rebuilt = try t.vault.createNote(in: .allNotes)
        #expect(rebuilt.notebook == "收件箱")
        #expect(t.isDirectory("Notebooks/收件箱"))
    }

    @Test("原子写入的临时文件、隐藏文件和 Notebooks 之外的路径不算 Note 的改动")
    func temporaryAndHiddenFilesAreIgnored() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/.dat.nosync904C.Rd1eRD", "temp")
        try t.write(".folio/pins.json", "[]")
        try t.write("Attachments/图.png", "png")

        let changes = try t.vault.reconcile(.paths([
            "Notebooks/工作/.dat.nosync904C.Rd1eRD", ".folio/pins.json", "Attachments/图.png",
        ]))

        #expect(changes.isEmpty)
        #expect(try t.vault.notes(in: .allNotes).isEmpty)
    }

    // MARK: - The open Note changed externally

    @Test("打开的 Note 在外部被修改、没有未保存的编辑：报告内容已变，读到外部版本，不生成 Conflict copy")
    func anExternalEditWithoutUnsavedEditsIsReloadedSilently() throws {
        let t = try TestVault()
        let note = try t.vault.save("Folio 里写的", to: t.vault.createNote(in: .notebook("收件箱")).id)
        try t.write(note.id.path, "Obsidian 里改的", modified: TestClock.date("2026-12-04 15:31:00"))

        let changes = try t.vault.reconcile(.paths([note.id.path]), unsavedEdits: [:])

        #expect(changes == [.noteModified(note.id)])
        #expect(try t.vault.body(of: note.id) == "Obsidian 里改的")
        #expect(try t.vault.notes(in: .allNotes).count == 1)
    }

    @Test("打开的 Note 在外部被修改、有未保存的编辑：保留本地版本，外部版本另存为同一 Notebook 里标明冲突时间的 Conflict copy")
    func anExternalEditWithUnsavedEditsBecomesAConflictCopy() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原文", modified: TestClock.date("2026-12-04 15:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "外部版本", modified: TestClock.date("2026-12-04 15:29:00"))
        t.clock.set(TestClock.date("2026-12-04 15:30:42"))

        let changes = try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "本地版本"])

        let copy = NoteID(path: "Notebooks/工作/周报 (冲突 2026-12-04 15.30).md")
        #expect(changes == [.conflictCopyCreated(copy, of: id)])
        #expect(try t.read(id.path) == "本地版本")
        #expect(try t.read(copy.path) == "外部版本")
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.title).sorted() == ["周报", "周报 (冲突 2026-12-04 15.30)"])
        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("同一分钟内第二次冲突：Conflict copy 的 Title 追加数字后缀")
    func asecondConflictInTheSameMinuteGetsANumberSuffix() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原文", modified: TestClock.date("2026-12-04 15:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "外部 1", modified: TestClock.date("2026-12-04 15:29:00"))
        try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "本地 1"])
        try t.write(id.path, "外部 2", modified: TestClock.date("2026-12-04 15:29:30"))

        let changes = try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "本地 2"])

        let second = NoteID(path: "Notebooks/工作/周报 (冲突 2026-12-04 15.30) 2.md")
        #expect(changes == [.conflictCopyCreated(second, of: id)])
        #expect(try t.read(second.path) == "外部 2")
        #expect(try t.read(id.path) == "本地 2")
    }

    @Test("Conflict copy 原样保留外部版本的 front matter；本地版本沿用磁盘上的 front matter")
    func conflictCopiesKeepFrontMatterVerbatim() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "---\ntags: [a]\n---\n原文", modified: TestClock.date("2026-12-04 15:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "---\ntags: [b]\n---\n外部版本", modified: TestClock.date("2026-12-04 15:29:00"))

        try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "本地版本"])

        #expect(try t.read("Notebooks/工作/周报 (冲突 2026-12-04 15.30).md") == "---\ntags: [b]\n---\n外部版本")
        #expect(try t.read(id.path) == "---\ntags: [b]\n---\n本地版本")
    }

    @Test("有未保存的编辑但文件没有被外部修改：什么都不做")
    func unsavedEditsWithoutAnExternalChangeAreLeftAlone() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原文")
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")

        let changes = try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "本地版本"])

        #expect(changes.isEmpty)
        #expect(try t.read(id.path) == "原文")
        #expect(try t.files(in: "Notebooks/工作") == ["周报.md"])
    }

    @Test("外部版本和未保存的编辑内容相同：不生成 Conflict copy")
    func identicalExternalAndLocalTextIsNotAConflict() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原文", modified: TestClock.date("2026-12-04 15:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "同样的修改", modified: TestClock.date("2026-12-04 15:29:00"))

        let changes = try t.vault.reconcile(.paths([id.path]), unsavedEdits: [id: "同样的修改"])

        #expect(changes == [.noteModified(id)])
        #expect(try t.files(in: "Notebooks/工作") == ["周报.md"])
    }

    @Test("外部修改后、对账之前 Folio 就保存了：外部版本另存为 Conflict copy，不被覆盖")
    func savingOverAnUnreconciledExternalEditKeepsBothVersions() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原文", modified: TestClock.date("2026-12-04 15:00:00"))
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "外部版本", modified: TestClock.date("2026-12-04 15:29:00"))

        try t.vault.save("本地版本", to: id)

        #expect(try t.read(id.path) == "本地版本")
        #expect(try t.read("Notebooks/工作/周报 (冲突 2026-12-04 15.30).md") == "外部版本")
        #expect(try t.vault.notes(in: .notebook("工作")).count == 2)
    }

    @Test("不在 iCloud 里的 Note 不需要下载，可以直接打开")
    func aLocalNoteNeedsNoDownload() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        #expect(t.vault.downloadState(of: note.id) == .local)
    }

    @Test("watcher 报告 Vault 根目录变化时，对账整个 Vault")
    func aChangeAtTheVaultRootReconcilesEverything() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/散落的笔记.md", "y")

        let changes = try t.vault.reconcile(.paths([""]))

        #expect(Set(changes) == [
            .noteAdded(NoteID(path: "Notebooks/工作/周报.md")),
            .noteAdded(NoteID(path: "Notebooks/散落的笔记.md")),
        ])
    }
}
