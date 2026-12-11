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
