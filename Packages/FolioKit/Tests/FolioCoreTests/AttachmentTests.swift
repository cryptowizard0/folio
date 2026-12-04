import Foundation
import Testing
import FolioCore

@Suite("Attachment")
struct AttachmentTests {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02])

    @Test("粘贴的图片存进 Attachments/，文件名是时间戳加 4 位随机串，返回相对 Note 所在目录的链接")
    func attachmentIsStoredUnderAttachmentsWithARelativeLink() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        let link = try t.vault.addAttachment(png, fileExtension: "png", to: note.id)

        let name = try #require(link.split(separator: "/").last.map(String.init))
        #expect(link == "../../Attachments/\(name)")
        #expect(name.wholeMatch(of: /20261204-153000-[a-z0-9]{4}\.png/) != nil)
        #expect(try Data(contentsOf: t.url("Attachments/\(name)")) == png)
    }

    @Test("外部子文件夹里的 Note 和散落 Note 得到按各自目录计算的链接")
    func linkFollowsTheNotesActualFolder() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/2026/Q1/周报.md")
        try t.write("Notebooks/散落.md")
        try t.vault.reconcile()

        let deep = try t.vault.addAttachment(png, fileExtension: "png", to: NoteID(path: "Notebooks/工作/2026/Q1/周报.md"))
        let loose = try t.vault.addAttachment(png, fileExtension: "png", to: NoteID(path: "Notebooks/散落.md"))

        #expect(deep.hasPrefix("../../../../Attachments/20261204-153000-"))
        #expect(loose.hasPrefix("../Attachments/20261204-153000-"))
    }

    @Test("同一秒内存的多个 Attachment 文件名各不相同，都保留下来")
    func attachmentsInTheSameSecondDontCollide() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        let links = try (0..<20).map { _ in try t.vault.addAttachment(png, fileExtension: "png", to: note.id) }

        #expect(Set(links).count == 20)
        #expect(try t.files(in: "Attachments").count == 20)
    }

    @Test("扩展名统一为小写；缺失或异常时用 png")
    func extensionIsNormalized() throws {
        let t = try TestVault()
        let note = try t.vault.createNote(in: .allNotes)

        #expect(try t.vault.addAttachment(png, fileExtension: "JPG", to: note.id).hasSuffix(".jpg"))
        #expect(try t.vault.addAttachment(png, fileExtension: "", to: note.id).hasSuffix(".png"))
        #expect(try t.vault.addAttachment(png, fileExtension: "../x", to: note.id).hasSuffix(".png"))
    }

    @Test("Note 在 Notebook 之间移动后，正文里的 Attachment 链接依然指向同一个文件")
    func linkStillResolvesAfterTheNoteMoves() throws {
        let t = try TestVault()
        try t.mkdir("Notebooks/工作")
        try t.mkdir("Notebooks/生活")
        let note = try t.vault.createNote(in: .notebook("工作"))
        let link = try t.vault.addAttachment(png, fileExtension: "png", to: note.id)

        let moved = try t.vault.move(note.id, to: "生活")

        let folder = t.url(moved.id.path).deletingLastPathComponent()
        #expect(try Data(contentsOf: folder.appending(path: link).standardizedFileURL) == png)
    }

    @Test("给不存在的 Note 存 Attachment 会报错，不留下文件")
    func attachingToAMissingNoteFails() throws {
        let t = try TestVault()
        let missing = NoteID(path: "Notebooks/收件箱/不存在.md")

        #expect(throws: VaultError.noteNotFound(missing)) {
            try t.vault.addAttachment(png, fileExtension: "png", to: missing)
        }
        #expect(try t.files(in: "Attachments").isEmpty)
    }
}
