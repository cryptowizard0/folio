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
}
