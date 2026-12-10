import Foundation
import Testing
import FolioCore

@Suite("移动 Note")
struct MoveNoteTests {
    @Test("把 Note 移到另一个 Notebook：文件搬过去，Title 和修改时间不变")
    func movingANoteToAnotherNotebook() throws {
        let t = try TestVault()
        try t.mkdir("Notebooks/读书笔记")
        try t.write("Notebooks/工作/周报.md", "正文", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.vault.reconcile()

        let moved = try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "读书笔记")

        #expect(moved.id == NoteID(path: "Notebooks/读书笔记/周报.md"))
        #expect(moved.notebook == "读书笔记")
        #expect(moved.modified == TestClock.date("2026-12-01 09:00:00"))
        #expect(!t.exists("Notebooks/工作/周报.md"))
        #expect(try t.read("Notebooks/读书笔记/周报.md") == "正文")
        #expect(try t.vault.notes(in: .notebook("读书笔记")).map(\.id) == [moved.id])
        #expect(try t.vault.notes(in: .notebook("工作")).isEmpty)
        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("目标 Notebook 里已有同名 Note 时，移过去的 Note 自动加数字后缀")
    func aTitleClashInTheTargetNotebookGetsANumberSuffix() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "工作的")
        try t.write("Notebooks/读书笔记/周报.md", "读书的")
        try t.write("Notebooks/读书笔记/2026/周报 2.md", "子文件夹里的")
        try t.vault.reconcile()

        let moved = try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "读书笔记")

        #expect(moved.title == "周报 3")
        #expect(try t.read("Notebooks/读书笔记/周报 3.md") == "工作的")
        #expect(try t.read("Notebooks/读书笔记/周报.md") == "读书的")
    }

    @Test("移动后正文里指向 Attachment 的相对链接仍然有效")
    func attachmentLinksStillResolveAfterAMove() throws {
        let t = try TestVault()
        let link = "../../Attachments/20261204-153012-a1b2.png"
        try t.write("Attachments/20261204-153012-a1b2.png", "png")
        try t.write("Notebooks/工作/有图.md", "看图：![](\(link))")
        try t.mkdir("Notebooks/读书笔记")
        try t.vault.reconcile()

        let moved = try t.vault.move(NoteID(path: "Notebooks/工作/有图.md"), to: "读书笔记")

        #expect(try t.vault.body(of: moved.id) == "看图：![](\(link))")
        let noteDirectory = t.url(moved.id.path).deletingLastPathComponent()
        let resolved = noteDirectory.appending(path: link).standardizedFileURL
        #expect(FileManager.default.fileExists(atPath: resolved.path))
    }

    @Test("子文件夹里的 Note 和散落 Note 移进 Notebook 后，正文里指向 Attachment 和其他本地文件的相对链接改写成新位置下的路径，修改时间不变")
    func relativeLinksAreRewrittenWhenTheFolderDepthChanges() throws {
        let t = try TestVault()
        try t.write("Attachments/a.png", "png")
        try t.write("Attachments/我的 图.png", "png")
        try t.write("Notebooks/工作/2026/Q1/参考.md", "参考")
        try t.write("Notebooks/工作/2026/Q1/周报.md", """
            ![图](../../../../Attachments/a.png "说明") 见 [参考](参考.md)，[外链](https://example.com/a.png)，[锚点](#标题)
            <img src="../../../../Attachments/a.png" width="200"> ![空格](<../../../../Attachments/我的 图.png>) ![编码](../../../../Attachments/%E6%88%91%E7%9A%84%20%E5%9B%BE.png)
            ```
            ![代码块里的不改](../../../../Attachments/a.png)
            ```
            """, modified: TestClock.date("2026-12-01 09:00:00"))
        try t.write("Notebooks/散落.md", "![](../Attachments/a.png)")
        try t.mkdir("Notebooks/读书笔记")
        try t.vault.reconcile()

        let deep = try t.vault.move(NoteID(path: "Notebooks/工作/2026/Q1/周报.md"), to: "读书笔记")
        let loose = try t.vault.move(NoteID(path: "Notebooks/散落.md"), to: "读书笔记")

        #expect(try t.vault.body(of: deep.id) == """
            ![图](../../Attachments/a.png "说明") 见 [参考](../工作/2026/Q1/参考.md)，[外链](https://example.com/a.png)，[锚点](#标题)
            <img src="../../Attachments/a.png" width="200"> ![空格](<../../Attachments/我的 图.png>) ![编码](../../Attachments/%E6%88%91%E7%9A%84%20%E5%9B%BE.png)
            ```
            ![代码块里的不改](../../../../Attachments/a.png)
            ```
            """)
        #expect(deep.modified == TestClock.date("2026-12-01 09:00:00"))
        #expect(try t.vault.body(of: loose.id) == "![](../../Attachments/a.png)")
        #expect(try t.vault.reconcile().isEmpty)
    }

    @Test("移到在外部被删掉的 Inbox 时自动重建 Inbox；移到不存在的其他 Notebook 会报错")
    func movingIntoAMissingNotebook() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.remove("Notebooks/收件箱")
        try t.vault.reconcile()

        #expect(throws: VaultError.notebookNotFound("不存在")) {
            try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "不存在")
        }
        let moved = try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "收件箱")

        #expect(moved.id == NoteID(path: "Notebooks/收件箱/周报.md"))
        #expect(t.exists("Notebooks/收件箱/周报.md"))
    }

    @Test("dryRun 给出移动后的 id（含重名后缀），但不搬文件、不改索引；也不会重建被删掉的 Inbox")
    func dryRunMovesNothing() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "工作的", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.write("Notebooks/读书笔记/周报.md", "读书的")
        try t.vault.reconcile()
        try t.remove("Notebooks/收件箱")
        let id = NoteID(path: "Notebooks/工作/周报.md")

        let planned = try t.vault.move(id, to: "读书笔记", dryRun: true)
        let toInbox = try t.vault.move(id, to: "收件箱", dryRun: true)

        #expect(planned.id == NoteID(path: "Notebooks/读书笔记/周报 2.md"))
        #expect(planned.modified == TestClock.date("2026-12-01 09:00:00"))
        #expect(toInbox.id == NoteID(path: "Notebooks/收件箱/周报.md"))
        #expect(try t.read(id.path) == "工作的")
        #expect(!t.exists("Notebooks/读书笔记/周报 2.md"))
        #expect(!t.exists("Notebooks/收件箱"))
        #expect(try t.vault.notes(in: .notebook("工作")).map(\.id) == [id])
        #expect(throws: VaultError.notebookNotFound("没有")) { try t.vault.move(id, to: "没有", dryRun: true) }
    }

    @Test("dryRun 返回的 Note 保留 Pinned（置顶会跟着 Note 走）")
    func dryRunKeepsThePin() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.mkdir("Notebooks/读书笔记")
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.vault.setPinned(true, for: id)

        #expect(try t.vault.move(id, to: "读书笔记", dryRun: true).isPinned)
    }
}
