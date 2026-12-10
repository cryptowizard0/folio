import CryptoKit
import Foundation
import Testing

@Suite("folio note create")
struct NoteCreateTests {
    private func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    @Test("一步在指定 Notebook 新建带 Title 和正文的 Note，返回 id、title 和 revision")
    func createsInNotebook() throws {
        let s = try CLISandbox()
        try FileManager.default.createDirectory(at: s.url("Notebooks/工作"), withIntermediateDirectories: true)

        let r = try s.run("note", "create", "--notebook", "工作", "--title", "周报", "--body", "本周完成了 CLI。", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["id"] == "Notebooks/工作/周报.md")
        #expect(j["title"] == "周报")
        #expect(j["notebook"] == "工作")
        #expect(j["revision"] == .string(sha256("本周完成了 CLI。")))
        #expect(try s.read("Notebooks/工作/周报.md") == "本周完成了 CLI。")
    }

    @Test("默认建在 Inbox；--body-stdin 原样读入含反引号、美元符和引号的正文；新 Note 不经对账就出现在 CLI 索引里")
    func defaultsToInboxWithStdinBody() throws {
        let s = try CLISandbox()
        let body = "# 命令\n\n```sh\necho \"$HOME\" `date`\n```\n"
        try s.run("note", "list") // builds the index

        let r = try s.run(["note", "create", "--title", "命令", "--body-stdin", "--json"], stdin: body)
        let list = try s.run("note", "list", "--no-sync", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["id"] == "Notebooks/收件箱/命令.md")
        #expect(try s.read("Notebooks/收件箱/命令.md") == body)
        #expect(try list.json()["notes"].array.compactMap { $0["title"].string } == ["命令"])
    }

    @Test("Title 遵守非法字符清理与同 Notebook 重名编号；不给 --title 是 Untitled note")
    func followsTheTitleRules() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/收件箱/周报.md", "旧")

        let clash = try s.run("note", "create", "--title", "周报", "--body", "新", "--json")
        let illegal = try s.run("note", "create", "--title", "a/b:c", "--json")
        let untitled = try s.run("note", "create", "--json")

        #expect(try clash.json()["id"] == "Notebooks/收件箱/周报 2.md")
        #expect(try s.read("Notebooks/收件箱/周报.md") == "旧")
        #expect(try illegal.json()["title"] == "a-b-c")
        #expect(untitled.exitCode == 0, "\(untitled)")
        #expect(try untitled.json()["title"].string?.hasPrefix("无标题") == true)
    }

    @Test("正文以 YAML front matter 开头：invalid_arguments（退出码 2），什么都不写")
    func rejectsFrontMatter() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "create", "--title", "周报", "--body", "---\ntags: [a]\n---\n正文", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        #expect(r.stdout.isEmpty)
        #expect(!s.exists("Notebooks/收件箱/周报.md"))
    }

    @Test("Notebook 不存在：not_found（退出码 3），不新建 Notebook")
    func missingNotebook() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "create", "--notebook", "不存在", "--title", "周报", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
        #expect(!s.exists("Notebooks/不存在"))
    }

    @Test("以 --- 开头的 --title 和 --body 照常当作值")
    func valuesThatLookLikeOptions() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "create", "--title", "--- 草稿", "--body", "--- 正文", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["title"] == "--- 草稿")
        #expect(try s.read("Notebooks/收件箱/--- 草稿.md") == "--- 正文")
    }

    @Test("--notebook 是 ..、../.. 或带 / 的路径：not_found（退出码 3），不会写到 Notebooks/ 之外")
    func notebookNameCantEscapeTheVault() throws {
        let s = try CLISandbox()

        for name in ["..", "../..", "../Books", "收件箱/.."] {
            let r = try s.run("note", "create", "--notebook", name, "--title", "逃逸", "--json")

            #expect(r.exitCode == 3, "\(r)")
            #expect(r.errorCode == "not_found")
        }
        #expect(!s.exists("逃逸.md"))
        #expect(!s.exists("Notebooks/逃逸.md"))
        #expect(!s.exists("Books/逃逸.md"))
        #expect(!FileManager.default.fileExists(atPath: s.vault.deletingLastPathComponent().appending(path: "逃逸.md").path))
    }

    @Test("--body 与 --body-stdin 同用是参数错误")
    func bodyAndStdinTogether() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "create", "--body", "a", "--body-stdin", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
    }

    @Test("人类可读模式输出新 Note 的 id 和 revision")
    func humanReadable() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "create", "--title", "周报", "--body", "x")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout == "Created Notebooks/收件箱/周报.md\nrevision \(sha256("x"))\n")
    }
}
