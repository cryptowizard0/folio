import CryptoKit
import Foundation
import Testing

@Suite("folio note edit")
struct NoteEditTests {
    static let id = "Notebooks/工作/周报.md"
    static let frontMatter = "---\ntags: [工作]\nsource: 外部工具\n---\n"

    private func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func sandbox(_ text: String = "# 周报\n\n- 写 CLI\n") throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write(Self.id, text, modified: CLISandbox.date("2026-11-04 09:00"))
        return s
    }

    // MARK: - Append

    @Test("--append 把文本作为新的一行追加到正文末尾，返回新的 revision")
    func append() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", Self.id, "--append", "- 写测试", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\n- 写测试\n")
        #expect(try r.json()["revision"] == .string(sha256("# 周报\n\n- 写 CLI\n- 写测试\n")))
        #expect(try r.json()["id"] == .string(Self.id))
    }

    @Test("--append-stdin 从标准输入读追加内容；以 - 开头的文本也照常当作值")
    func appendFromStdin() throws {
        let s = try sandbox("- 写 CLI")

        let r = try s.run(["note", "edit", Self.id, "--append-stdin"], stdin: "```sh\necho \"$HOME\"\n```\n")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read(Self.id) == "- 写 CLI\n```sh\necho \"$HOME\"\n```\n")
    }

    // MARK: - Whole body

    @Test("--body 全量写入正文，磁盘上原有的 front matter 字节不变")
    func writeKeepsFrontMatter() throws {
        let s = try sandbox(Self.frontMatter + "旧正文\n")

        let r = try s.run("note", "edit", Self.id, "--body", "新正文\n", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read(Self.id) == Self.frontMatter + "新正文\n")
        #expect(try r.json()["revision"] == .string(sha256(Self.frontMatter + "新正文\n")))
    }

    @Test("--body-stdin 从标准输入读入整篇正文")
    func writeFromStdin() throws {
        let s = try sandbox()
        let body = "# 周报\n\n`code` 与 $PATH 与 \"引号\"\n"

        let r = try s.run(["note", "edit", Self.id, "--body-stdin"], stdin: body)

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read(Self.id) == body)
    }

    @Test("写入的正文以 YAML front matter 开头：invalid_arguments（退出码 2），文件不变")
    func rejectsFrontMatter() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", Self.id, "--body", "---\ntitle: x\n---\n正文", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        #expect(try r.errorJSON()["error"]["message"].string?.contains("front matter") == true, "\(r)")
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\n")
    }

    @Test("以 --- 或 -- 开头的文本照常当作 --body、--append、--replace、--with 的值（如 Markdown 分隔线）")
    func valuesThatLookLikeOptions() throws {
        let s = try sandbox("正文\n")

        let body = try s.run("note", "edit", Self.id, "--body", "--- 分隔线上方\n", "--json")
        let append = try s.run("note", "edit", Self.id, "--append", "---", "--json")
        let replace = try s.run("note", "edit", Self.id, "--replace", "--- 分隔线上方", "--with", "-- 引言", "--json")
        let equals = try s.run("note", "edit", Self.id, "--append=--- 结尾", "--json")

        #expect(body.exitCode == 0, "\(body)")
        #expect(append.exitCode == 0, "\(append)")
        #expect(replace.exitCode == 0, "\(replace)")
        #expect(equals.exitCode == 0, "\(equals)")
        #expect(try s.read(Self.id) == "-- 引言\n---\n--- 结尾\n")
    }

    // MARK: - Replace

    @Test("--replace --with 精确替换正文中唯一的一处，front matter 里的同样文字不动")
    func replaceUnique() throws {
        let s = try sandbox("---\nstatus: 50%\n---\n进度：50%\n")

        let r = try s.run("note", "edit", Self.id, "--replace", "50%", "--with", "80%")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try s.read(Self.id) == "---\nstatus: 50%\n---\n进度：80%\n")
    }

    @Test("--replace 的原文一处都没有：not_found（退出码 3），文件不变")
    func replaceNotFound() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", Self.id, "--replace", "不存在", "--with", "x", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(r.errorCode == "not_found")
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\n")
    }

    @Test("--replace 的原文出现多处：ambiguous（退出码 5）并给出次数，文件不变；--replace-all 才全部替换")
    func replaceSeveral() throws {
        let s = try sandbox("TODO a\nTODO b\n")

        let refused = try s.run("note", "edit", Self.id, "--replace", "TODO", "--with", "DONE", "--json")
        let unchanged = try s.read(Self.id)
        let all = try s.run("note", "edit", Self.id, "--replace", "TODO", "--with", "DONE", "--replace-all")

        #expect(refused.exitCode == 5, "\(refused)")
        #expect(refused.errorCode == "ambiguous")
        #expect(try refused.errorJSON()["error"]["occurrences"] == 2)
        #expect(unchanged == "TODO a\nTODO b\n")
        #expect(all.exitCode == 0, "\(all)")
        #expect(try s.read(Self.id) == "DONE a\nDONE b\n")
    }

    // MARK: - Optimistic locking

    @Test("--if-match 带上 note get 读到的 revision：一致就写，返回的新 revision 可接着用")
    func ifMatchCurrentRevision() throws {
        let s = try sandbox()
        let read = try s.run("note", "get", Self.id, "--json").json()["revision"].string ?? ""

        let first = try s.run("note", "edit", Self.id, "--append", "a", "--if-match", read, "--json")
        let next = try first.json()["revision"].string ?? ""
        let second = try s.run("note", "edit", Self.id, "--append", "b", "--if-match", next, "--json")

        #expect(first.exitCode == 0, "\(first)")
        #expect(second.exitCode == 0, "\(second)")
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\na\nb\n")
    }

    @Test("读完之后文件被改过（修改时间相同也算）：revision_mismatch（退出码 4），给出 expected / actual，不写")
    func ifMatchStaleRevision() throws {
        let s = try sandbox()
        let read = try s.run("note", "get", Self.id, "--json").json()["revision"].string ?? ""
        let changed = "# 周报\n\n- 用户在 Folio 里改的\n"
        try s.write(Self.id, changed, modified: CLISandbox.date("2026-11-04 09:00"))

        let r = try s.run("note", "edit", Self.id, "--body", "Agent 的版本", "--if-match", read, "--json")

        #expect(r.exitCode == 4, "\(r)")
        #expect(r.errorCode == "revision_mismatch")
        let error = try r.errorJSON()["error"]
        #expect(error["expected"] == .string(read))
        #expect(error["actual"] == .string(sha256(changed)))
        #expect(r.stdout.isEmpty)
        #expect(try s.read(Self.id) == changed)
    }

    // MARK: - Dry run

    @Test("--dry-run 输出编辑后的正文和 revision，不写盘、不改修改时间")
    func dryRun() throws {
        let s = try sandbox(Self.frontMatter + "进度：50%\n")

        let r = try s.run("note", "edit", Self.id, "--replace", "50%", "--with", "80%", "--dry-run", "--json")
        let after = try s.run("note", "get", Self.id, "--json").json()

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["dryRun"] == true)
        #expect(j["content"] == "进度：80%\n")
        #expect(j["revision"] == .string(sha256(Self.frontMatter + "进度：80%\n")))
        #expect(try s.read(Self.id) == Self.frontMatter + "进度：50%\n")
        #expect(after["modified"] == "2026-11-04T09:00:00Z")
    }

    @Test("--dry-run 照样做 --if-match 校验：失配返回退出码 4")
    func dryRunChecksRevision() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", Self.id, "--append", "x", "--if-match", "stale", "--dry-run", "--json")

        #expect(r.exitCode == 4, "\(r)")
        #expect(r.errorCode == "revision_mismatch")
    }

    // MARK: - Index and Conflict copies

    @Test("CLI 索引落后于磁盘时编辑：不生成 Conflict copy，只局部更新索引、不扫全盘")
    func staleIndexMakesNoConflictCopy() throws {
        let s = try sandbox("第一条\n")
        try s.run("note", "list") // the CLI index records the old modification time
        try s.write(Self.id, "第一条\n用户在 Folio 里加的\n", modified: CLISandbox.date("2026-12-01 09:00"))
        try s.write("Notebooks/读书/外部.md", "别处新增")

        let r = try s.run("note", "edit", Self.id, "--append", "Agent 加的")
        let list = try s.run("note", "list", "--no-sync", "--json").json()

        #expect(r.exitCode == 0, "\(r)")
        #expect(s.contents(of: s.url("Notebooks/工作")) == ["周报.md"])
        #expect(try s.read(Self.id) == "第一条\n用户在 Folio 里加的\nAgent 加的\n")
        let notes = list["notes"].array
        #expect(notes.compactMap { $0["title"].string } == ["周报"], "edit must not reconcile the whole Vault")
        #expect(notes.first?["snippet"].string?.contains("Agent 加的") == true, "the edited Note is re-indexed")
    }

    // MARK: - Addressing

    @Test("--notebook + --title 直查磁盘定位要编辑的 Note")
    func byNotebookAndTitle() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", "--notebook", "工作", "--title", "周报", "--append", "x", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["id"] == .string(Self.id))
    }

    @Test("仅 --title 先对账再定位；多篇同名返回 ambiguous（退出码 5）和候选列表，什么都不写")
    func byTitleAmbiguous() throws {
        let s = try sandbox()
        try s.write("Notebooks/读书/周报.md", "另一篇")

        let r = try s.run("note", "edit", "--title", "周报", "--append", "x", "--json")

        #expect(r.exitCode == 5, "\(r)")
        let ids = try r.errorJSON()["error"]["candidates"].array.compactMap { $0["id"].string }
        #expect(ids == [Self.id, "Notebooks/读书/周报.md"])
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\n")
        #expect(try s.read("Notebooks/读书/周报.md") == "另一篇")
    }

    @Test("仅 --title 加 --no-sync：跳过对账查旧索引，找不到外部新建的 Note 时报 not_found 且不写")
    func byTitleNoSync() throws {
        let s = try sandbox()
        try s.run("note", "list")
        try s.write("Notebooks/工作/外部新建.md", "x")

        let stale = try s.run("note", "edit", "--title", "外部新建", "--no-sync", "--append", "y", "--json")
        let synced = try s.run("note", "edit", "--title", "外部新建", "--append", "y", "--json")

        #expect(stale.exitCode == 3, "\(stale)")
        #expect(synced.exitCode == 0, "\(synced)")
        #expect(try s.read("Notebooks/工作/外部新建.md") == "x\ny\n")
    }

    @Test("Note 不存在：not_found（退出码 3）")
    func missingNote() throws {
        let s = try sandbox()

        let r = try s.run("note", "edit", "Notebooks/工作/没有.md", "--append", "x", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(!s.exists("Notebooks/工作/没有.md"))
    }

    // MARK: - Arguments

    @Test("编辑方式缺失、多于一种、--with 缺 --replace、--replace-all 缺 --replace：都是参数错误（退出码 2）")
    func argumentErrors() throws {
        let s = try sandbox()

        let cases: [[String]] = [
            [],
            ["--append", "a", "--body", "b"],
            ["--with", "x"],
            ["--replace", "x"],
            ["--append", "a", "--replace-all"],
        ]
        for extra in cases {
            let r = try s.run(["note", "edit", Self.id, "--json"] + extra)
            #expect(r.exitCode == 2, "\(r)")
            #expect(r.errorCode == "invalid_arguments", "\(r)")
        }
        #expect(try s.read(Self.id) == "# 周报\n\n- 写 CLI\n")
    }
}
