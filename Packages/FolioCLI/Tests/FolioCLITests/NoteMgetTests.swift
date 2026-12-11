import Foundation
import Testing

@Suite("folio note mget")
struct NoteMgetTests {
    static let weekly = "Notebooks/工作/周报.md"
    static let diary = "Notebooks/个人/日记.md"
    static let weeklyText = "---\ntags: [工作]\n---\n# 周报\n\n本周完成了 CLI。\n\n## 下周\n\n- 写测试\n"
    static let diaryText = "# 日记\n\n今天天气不错。\n"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write(Self.weekly, Self.weeklyText, modified: CLISandbox.date("2026-11-04 09:00"))
        try s.write(Self.diary, Self.diaryText, modified: CLISandbox.date("2026-11-05 21:00"))
        return s
    }

    @Test("全部成功：退出码 0，notes 按传入顺序，每篇字段和 note get --json 完全一致，errors 为空")
    func allSucceed() throws {
        let s = try sandbox()

        let r = try s.run("note", "mget", Self.diary, Self.weekly, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j.keys == ["notes", "errors"])
        #expect(j["errors"] == .array([]))
        #expect(j["notes"].count == 2)
        #expect(j["notes"][0] == (try s.run("note", "get", Self.diary, "--json").json()))
        #expect(j["notes"][1] == (try s.run("note", "get", Self.weekly, "--json").json()))
    }

    // MARK: - Reading parts

    @Test("--outline：每篇只有大纲（标题、级别、正文行号），和 note get --outline --json 一致，不带正文")
    func outline() throws {
        let s = try sandbox()

        let r = try s.run("note", "mget", Self.weekly, Self.diary, "--outline", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let notes = try r.json()["notes"]
        #expect(notes[0]["outline"].array.map { $0["text"].string } == ["周报", "下周"])
        #expect(notes[0]["outline"].array.map { $0["level"].int } == [1, 2])
        #expect(notes[0]["outline"].array.map { $0["line"].int } == [1, 5])
        #expect(notes[0]["content"] == .missing)
        #expect(notes[0] == (try s.run("note", "get", Self.weekly, "--outline", "--json").json()))
        #expect(notes[1] == (try s.run("note", "get", Self.diary, "--outline", "--json").json()))
    }

    @Test("--max-chars n：超过 n 个字符的正文截到前 n 个，带 truncated 标记和原始长度；正好 n 个不截，和 note get 一致")
    func maxChars() throws {
        let s = try sandbox()

        // The diary's body is 14 characters, the weekly report's 31.
        let r = try s.run("note", "mget", Self.weekly, Self.diary, "--max-chars", "14", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let notes = try r.json()["notes"]
        #expect(notes[0]["content"] == "# 周报\n\n本周完成了 CL")
        #expect(notes[0]["truncated"] == true)
        #expect(notes[0]["totalChars"] == 31)
        #expect(notes[0]["revision"] == (try s.run("note", "get", Self.weekly, "--json").json()["revision"]))
        #expect(notes[1] == (try s.run("note", "get", Self.diary, "--json").json()))
        #expect(notes[1]["truncated"] == .missing)
    }

    @Test("参数错误（退出码 2）：没有 id、--max-chars 不是正整数、--outline 和 --max-chars 同用、不支持的 --lines / --title / --raw")
    func invalidArguments() throws {
        let s = try sandbox()

        for arguments in [
            [String](),
            [Self.weekly, "--max-chars", "0"],
            [Self.weekly, "--max-chars", "-1"],
            [Self.weekly, "--max-chars", "abc"],
            [Self.weekly, "--outline", "--max-chars", "10"],
            [Self.weekly, "--lines", "1:2"],
            [Self.weekly, "--title", "周报"],
            [Self.weekly, "--raw"],
        ] {
            let r = try s.run(["note", "mget", "--json"] + arguments)
            #expect(r.exitCode == 2, "\(r)")
            #expect(r.errorCode == "invalid_arguments")
            #expect(r.stdout.isEmpty)
        }
    }

    // MARK: - Human-readable

    @Test("人类可读：每篇以 ==> id <== 开头、篇与篇之间空一行，截断的注明截到多少、原本多少；失败的写到 stderr")
    func humanReadable() throws {
        let s = try sandbox()
        let missing = "Notebooks/工作/没有.md"

        let r = try s.run("note", "mget", Self.weekly, missing, Self.diary, "--max-chars", "14")

        #expect(r.exitCode == 10, "\(r)")
        #expect(r.stdout == """
            ==> Notebooks/工作/周报.md <==
            # 周报

            本周完成了 CL
            [truncated: 14 of 31 characters]

            ==> Notebooks/个人/日记.md <==
            # 日记

            今天天气不错。

            """)
        #expect(r.stderr.contains("error: \(missing): No Note at '\(missing)'."), "\(r)")
        #expect(r.stderr.contains("hint: "))
    }

    @Test("人类可读的 --outline：每篇一段，和 note get --outline 的格式一样")
    func outlineHumanReadable() throws {
        let s = try sandbox()

        let r = try s.run("note", "mget", Self.weekly, Self.diary, "--outline")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout == "==> \(Self.weekly) <==\n1  # 周报\n5    ## 下周\n\n==> \(Self.diary) <==\n1  # 日记\n")
    }

    // MARK: - Failures

    /// What `note get <id> --json` reports on stderr for `id`, with `id` added: what mget puts in `errors`.
    private func getError(_ s: CLISandbox, _ id: String) throws -> JSON {
        guard case .object(var fields) = try s.run("note", "get", id, "--json").errorJSON()["error"] else {
            Issue.record("note get \(id) didn't fail")
            return .missing
        }
        fields["id"] = .string(id)
        return .object(fields)
    }

    @Test("部分失败：退出码 10（partial），stdout 仍是完整的 {notes, errors}；errors 每项是 note get 的错误对象加上 id")
    func partialFailure() throws {
        let s = try sandbox()
        let missing = "Notebooks/工作/没有.md"

        let r = try s.run("note", "mget", Self.weekly, missing, Self.diary, "--json")

        #expect(r.exitCode == 10, "\(r)")
        let j = try r.json()
        #expect(j["notes"].array.map { $0["id"].string } == [Self.weekly, Self.diary])
        #expect(j["errors"].count == 1)
        #expect(j["errors"][0]["code"] == "not_found")
        #expect(j["errors"][0] == (try getError(s, missing)))
        #expect(!r.stderr.contains("partial"), "partial is only an exit code, never an error object")
    }

    @Test("全部失败：退出码取第一个错误的（和 note get 读这一篇失败时一样），stdout 仍是 {notes: [], errors}，errors 按传入顺序")
    func allFail() throws {
        let s = try sandbox()
        let missing = "Notebooks/工作/没有.md"
        s.environment["FOLIO_TEST_ICLOUD_NOT_DOWNLOADED"] = Self.weekly

        let downloadFirst = try s.run("note", "mget", Self.weekly, missing, "--json")
        let missingFirst = try s.run("note", "mget", missing, Self.weekly, "--json")

        #expect(downloadFirst.exitCode == 7, "\(downloadFirst)")
        #expect(try downloadFirst.json()["notes"] == .array([]))
        #expect(try downloadFirst.json()["errors"] == .array([try getError(s, Self.weekly), try getError(s, missing)]))
        #expect(try downloadFirst.json()["errors"][0]["code"] == "not_downloaded")
        #expect(missingFirst.exitCode == 3, "\(missingFirst)")
        #expect(try missingFirst.json()["errors"].array.map { $0["code"].string } == ["not_found", "not_downloaded"])
    }

    @Test("iCloud 未下载的那篇进 errors，其余照常返回（退出码 10）")
    func notDownloadedIsPartial() throws {
        let s = try sandbox()
        s.environment["FOLIO_TEST_ICLOUD_NOT_DOWNLOADED"] = Self.weekly

        let r = try s.run("note", "mget", Self.weekly, Self.diary, "--json")

        #expect(r.exitCode == 10, "\(r)")
        #expect(try r.json()["notes"].array.map { $0["id"].string } == [Self.diary])
        #expect(try r.json()["errors"] == .array([try getError(s, Self.weekly)]))
    }
}
