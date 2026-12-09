import Foundation
import Testing

@Suite("folio attachment add")
struct AttachmentAddTests {
    static let id = "Notebooks/工作/周报.md"
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write(Self.id, "正文\n", modified: CLISandbox.date("2026-11-04 09:00"))
        try Self.png.write(to: s.base.appending(path: "截图.PNG"))
        return s
    }

    @Test("把本地图片存进 Attachments/，返回相对于 Note 所在目录的链接；Note 本身不改")
    func addsAttachment() throws {
        let s = try sandbox()

        let r = try s.run("attachment", "add", s.base.appending(path: "截图.PNG").path, "--note", Self.id, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        let path = try #require(j["path"].string)
        #expect(path.hasPrefix("Attachments/") && path.hasSuffix(".png"), "\(path)")
        #expect(j["link"] == .string("../../" + path))
        #expect(j["markdown"] == .string("![](../../\(path))"))
        #expect(j["note"] == .string(Self.id))
        #expect(try Data(contentsOf: s.url(path)) == Self.png)
        #expect(try s.read(Self.id) == "正文\n")
    }

    @Test("Note 在 Notebook 的子文件夹里：链接多一层 ../；相对路径按当前目录解析")
    func linkFromSubfolder() throws {
        let s = try sandbox()
        try s.write("Notebooks/工作/2026/周报.md", "x")

        let r = try s.run(["attachment", "add", "截图.PNG", "--note", "Notebooks/工作/2026/周报.md", "--json"], in: s.base)

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["link"].string?.hasPrefix("../../../Attachments/") == true, "\(r)")
    }

    @Test("人类可读模式只输出可直接插入正文的 Markdown 图片链接")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("attachment", "add", s.base.appending(path: "截图.PNG").path, "--note", Self.id)

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.hasPrefix("![](../../Attachments/") && r.stdout.hasSuffix(".png)\n"), "\(r)")
    }

    @Test("用 --notebook + --title 指定 Note")
    func byNotebookAndTitle() throws {
        let s = try sandbox()

        let r = try s.run("attachment", "add", s.base.appending(path: "截图.PNG").path,
                          "--notebook", "工作", "--title", "周报", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["note"] == .string(Self.id))
    }

    @Test("本地文件不存在：not_found（退出码 3）；不是图片：invalid_arguments（退出码 2）；都不写 Attachments/")
    func fileErrors() throws {
        let s = try sandbox()
        try s.write(s.base.appending(path: "说明.txt"), "text")

        let missing = try s.run("attachment", "add", s.base.appending(path: "没有.png").path, "--note", Self.id, "--json")
        let notImage = try s.run("attachment", "add", s.base.appending(path: "说明.txt").path, "--note", Self.id, "--json")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(missing.errorCode == "not_found")
        #expect(notImage.exitCode == 2, "\(notImage)")
        #expect(notImage.errorCode == "invalid_arguments")
        #expect(s.contents(of: s.url("Attachments")).isEmpty)
    }

    @Test("Note 不存在：not_found（退出码 3）；没指定 Note：参数错误（退出码 2）")
    func noteErrors() throws {
        let s = try sandbox()
        let file = s.base.appending(path: "截图.PNG").path

        let missing = try s.run("attachment", "add", file, "--note", "Notebooks/工作/没有.md", "--json")
        let unnamed = try s.run("attachment", "add", file, "--json")

        #expect(missing.exitCode == 3, "\(missing)")
        #expect(unnamed.exitCode == 2, "\(unnamed)")
        #expect(s.contents(of: s.url("Attachments")).isEmpty)
    }
}
