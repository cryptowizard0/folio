import CryptoKit
import Foundation
import Testing

@Suite("folio note get")
struct NoteGetTests {
    static let text = "---\ntags: [工作]\n---\n# 周报\n\n本周完成了 CLI。\n\n## 下周\n\n- 写测试\n"
    static let body = "# 周报\n\n本周完成了 CLI。\n\n## 下周\n\n- 写测试\n"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", Self.text, modified: CLISandbox.date("2026-11-04 09:00"))
        return s
    }

    /// The SHA-256 of the file's bytes, lower-case hex: worked out independently of the CLI.
    private func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Addressing

    @Test("按 NoteID 读取：正文（不含 front matter）、元数据和基于内容哈希的 revision")
    func byID() throws {
        let s = try sandbox()

        let r = try s.run("note", "get", "Notebooks/工作/周报.md", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["id"] == "Notebooks/工作/周报.md")
        #expect(j["title"] == "周报")
        #expect(j["notebook"] == "工作")
        #expect(j["tags"] == .array(["工作"]))
        #expect(j["modified"] == "2026-11-04T09:00:00Z")
        #expect(j["revision"] == .string(sha256(Self.text)))
        #expect(j["content"] == .string(Self.body))
    }

    @Test("人类可读模式只输出正文")
    func humanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "get", "Notebooks/工作/周报.md")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout == Self.body)
    }

    @Test("--notebook + --title 直接查磁盘：不在索引里的 Note 也能找到，且不触发全盘对账")
    func byNotebookAndTitleWithoutSync() throws {
        let s = try sandbox()
        try s.run("note", "list") // builds the index
        try s.write("Notebooks/工作/新笔记.md", "新内容")
        try s.write("Notebooks/读书/外部.md", "别处新增")

        let r = try s.run("note", "get", "--notebook", "工作", "--title", "新笔记", "--json")
        let list = try s.run("note", "list", "--no-sync", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["id"] == "Notebooks/工作/新笔记.md")
        let titles = try list.json()["notes"].array.compactMap { $0["title"].string }
        #expect(!titles.contains("外部"), "note get by Notebook + Title must not reconcile the Vault")
    }

    @Test("按 NoteID 读取不扫全盘")
    func byIDDoesNotSync() throws {
        let s = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/读书/外部.md", "别处新增")

        try s.run("note", "get", "Notebooks/工作/周报.md")
        let list = try s.run("note", "list", "--no-sync", "--json")

        let titles = try list.json()["notes"].array.compactMap { $0["title"].string }
        #expect(!titles.contains("外部"))
    }

    @Test("仅 --title：默认先增量对账再查索引，能找到外部新建的 Note；--no-sync 时查旧索引报 not_found")
    func byTitleSyncsFirst() throws {
        let s = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/读书/人类简史.md", "认知革命")

        let stale = try s.run("note", "get", "--title", "人类简史", "--no-sync", "--json")
        let fresh = try s.run("note", "get", "--title", "人类简史", "--json")

        #expect(stale.exitCode == 3, "\(stale)")
        #expect(stale.errorCode == "not_found")
        #expect(fresh.exitCode == 0, "\(fresh)")
        #expect(try fresh.json()["id"] == "Notebooks/读书/人类简史.md")
    }

    @Test("标题不区分大小写")
    func titleIsCaseInsensitive() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/Weekly Report.md", "x")

        let r = try s.run("note", "get", "--notebook", "工作", "--title", "weekly report", "--json")

        #expect(try r.json()["title"] == "Weekly Report", "\(r)")
    }

    @Test("多篇同名：绝不猜测，返回 ambiguous（退出码 5）并列出全部候选 NoteID")
    func ambiguousTitle() throws {
        let s = try sandbox()
        try s.write("Notebooks/个人/周报.md", "另一篇")

        let r = try s.run("note", "get", "--title", "周报", "--json")

        #expect(r.exitCode == 5, "\(r)")
        #expect(r.stdout.isEmpty)
        let error = try r.errorJSON()["error"]
        #expect(error["code"] == "ambiguous")
        #expect(error["candidates"].array.map { $0["id"].string } == ["Notebooks/个人/周报.md", "Notebooks/工作/周报.md"])
        #expect(error["candidates"][0]["notebook"] == "个人")
    }

    @Test("人类可读的歧义错误逐行列出候选")
    func ambiguousTitleHumanReadable() throws {
        let s = try sandbox()
        try s.write("Notebooks/个人/周报.md", "另一篇")

        let r = try s.run("note", "get", "--title", "周报")

        #expect(r.exitCode == 5)
        #expect(r.stderr.contains("  Notebooks/个人/周报.md\n"))
        #expect(r.stderr.contains("  Notebooks/工作/周报.md\n"))
    }

    @Test("找不到：NoteID、Notebook 内标题或 Notebook 本身不存在都报 not_found（退出码 3）")
    func notFound() throws {
        let s = try sandbox()

        for arguments in [
            ["Notebooks/工作/没有.md"],
            ["--notebook", "工作", "--title", "没有"],
            ["--notebook", "没有", "--title", "周报"],
            ["--title", "没有"],
        ] {
            let r = try s.run(["note", "get", "--json"] + arguments)
            #expect(r.exitCode == 3, "\(r)")
            #expect(r.errorCode == "not_found")
        }
    }

    @Test("寻址参数组合不对是参数错误（退出码 2）")
    func invalidAddress() throws {
        let s = try sandbox()

        for arguments in [
            [String](),
            ["Notebooks/工作/周报.md", "--title", "周报"],
            ["--notebook", "工作"],
        ] {
            let r = try s.run(["note", "get", "--json"] + arguments)
            #expect(r.exitCode == 2, "\(r)")
            #expect(r.errorCode == "invalid_arguments")
        }
    }

    // MARK: - Reading parts

    @Test("--raw 返回含 front matter 的完整原文")
    func raw() throws {
        let s = try sandbox()

        let r = try s.run("note", "get", "Notebooks/工作/周报.md", "--raw", "--json")

        #expect(try r.json()["content"] == .string(Self.text), "\(r)")
        #expect(try r.json()["revision"] == .string(sha256(Self.text)))
    }

    @Test("--outline 返回标题大纲与正文行号，跳过代码块里的 #")
    func outline() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/长文.md", "---\na: 1\n---\n# 一\n\n```\n# 不是标题\n```\n## 二 ##\n文字\n### 三\n")

        let r = try s.run("note", "get", "Notebooks/工作/长文.md", "--outline", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let outline = try r.json()["outline"]
        #expect(outline.array.map { $0["text"].string } == ["一", "二", "三"])
        #expect(outline.array.map { $0["level"].int } == [1, 2, 3])
        #expect(outline.array.map { $0["line"].int } == [1, 6, 8])
        #expect(try r.json()["content"] == .missing)
    }

    @Test("--outline 人类可读：行号加缩进的标题")
    func outlineHumanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "get", "Notebooks/工作/周报.md", "--outline")

        #expect(r.stdout == "1  # 周报\n5    ## 下周\n", "\(r)")
    }

    @Test("--lines 按正文行号读取闭区间，越界自动截断")
    func lines() throws {
        let s = try sandbox()

        let middle = try s.run("note", "get", "Notebooks/工作/周报.md", "--lines", "3:5", "--json")
        let tail = try s.run("note", "get", "Notebooks/工作/周报.md", "--lines", "5:", "--json")
        let beyond = try s.run("note", "get", "Notebooks/工作/周报.md", "--lines", "6:100")

        #expect(try middle.json()["content"] == "本周完成了 CLI。\n\n## 下周", "\(middle)")
        #expect(try middle.json()["lines"]["start"] == 3)
        #expect(try middle.json()["lines"]["end"] == 5)
        #expect(try middle.json()["lines"]["total"] == 7)
        #expect(try tail.json()["content"] == "## 下周\n\n- 写测试")
        #expect(beyond.stdout == "\n- 写测试\n")
    }

    @Test("--lines 格式错误或与 --outline 同用是参数错误")
    func invalidLines() throws {
        let s = try sandbox()

        for arguments in [["--lines", "abc"], ["--lines", "5:3"], ["--lines", "0:2"], ["--lines", "1:2", "--outline"]] {
            let r = try s.run(["note", "get", "Notebooks/工作/周报.md", "--json"] + arguments)
            #expect(r.exitCode == 2, "\(r)")
        }
    }

    // MARK: - iCloud and permissions

    @Test("iCloud 尚未下载的 Note 报 not_downloaded（退出码 7）")
    func notDownloaded() throws {
        let s = try sandbox()
        s.environment["FOLIO_TEST_ICLOUD_NOT_DOWNLOADED"] = "Notebooks/工作/周报.md"

        let r = try s.run("note", "get", "Notebooks/工作/周报.md", "--json")

        #expect(r.exitCode == 7, "\(r)")
        #expect(r.errorCode == "not_downloaded")
    }

    @Test("没有读权限报 permission_denied（退出码 9）")
    func permissionDenied() throws {
        let s = try sandbox()
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: s.url("Notebooks/工作/周报.md").path)

        let r = try s.run("note", "get", "Notebooks/工作/周报.md", "--json")

        #expect(r.exitCode == 9, "\(r)")
        #expect(r.errorCode == "permission_denied")
    }
}
