import Foundation
import Testing

/// `folio note list --modified-since / --modified-before` (#30). "Now" is fixed with the `FOLIO_TEST_NOW` test hook
/// and the local time zone with `TZ`, so nothing depends on when or where the tests run.
@Suite("folio note list --modified-since / --modified-before")
struct NoteListModifiedTests {
    /// Now: 2026-11-08 12:00 UTC (20:00 in Shanghai). Local time zone: Asia/Shanghai (UTC+8).
    private func sandbox(notes: [(path: String, modified: String)]) throws -> CLISandbox {
        let s = try CLISandbox()
        s.environment["FOLIO_TEST_NOW"] = "2026-11-08T12:00:00Z"
        s.environment["TZ"] = "Asia/Shanghai"
        for note in notes {
            try s.write(note.path, "正文", modified: CLISandbox.date(note.modified))
        }
        return s
    }

    private func titles(_ r: CLIResult) throws -> [String?] {
        try r.json()["notes"].array.map { $0["title"].string }
    }

    @Test("YYYY-MM-DD 是本机时区的零点；区间左闭右开：等于 since 的包含，等于 before 的不包含")
    func dateIsLocalMidnightAndRangeIsHalfOpen() throws {
        // 2026-11-02 00:00 in Shanghai is 2026-11-01 16:00 UTC.
        let s = try sandbox(notes: [
            ("Notebooks/工作/周一零点.md", "2026-11-01 16:00"),
            ("Notebooks/工作/周日深夜.md", "2026-11-01 15:59"),
        ])

        let since = try s.run("note", "list", "--modified-since", "2026-11-02", "--json")
        let before = try s.run("note", "list", "--modified-before", "2026-11-02", "--json")

        #expect(since.exitCode == 0, "\(since)")
        #expect(try titles(since) == ["周一零点"], "\(since)")
        #expect(try titles(before) == ["周日深夜"], "\(before)")
        #expect(try before.json()["total"] == 1)
    }

    @Test("相对时长 12h / 7d / 2w 从当前时间向前推算，正好落在边界上的包含")
    func relativeDurationsCountBackFromNow() throws {
        let s = try sandbox(notes: [
            ("Notebooks/工作/十二小时整.md", "2026-11-08 00:00"),
            ("Notebooks/工作/七天整.md", "2026-11-01 12:00"),
            ("Notebooks/工作/两周整.md", "2026-10-25 12:00"),
            ("Notebooks/工作/两周多.md", "2026-10-25 11:59"),
        ])

        let hours = try s.run("note", "list", "--modified-since", "12h", "--json")
        let days = try s.run("note", "list", "--modified-since", "7d", "--json")
        let weeks = try s.run("note", "list", "--modified-since", "2w", "--json")

        #expect(try titles(hours) == ["十二小时整"], "\(hours)")
        #expect(try titles(days) == ["十二小时整", "七天整"], "\(days)")
        #expect(try titles(weeks) == ["十二小时整", "七天整", "两周整"], "\(weeks)")
    }

    @Test("since 和 before 一起用，能和 --notebook、--tag、--pinned、--sort、--limit、--offset 组合；total 是分页前的数")
    func combinesWithTheOtherFilters() throws {
        let s = try sandbox(notes: [
            ("Notebooks/工作/甲.md", "2026-11-05 09:00"),
            ("Notebooks/工作/乙.md", "2026-11-04 09:00"),
            ("Notebooks/工作/丙.md", "2026-11-03 09:00"),
            ("Notebooks/工作/上月.md", "2026-10-20 09:00"),
            ("Notebooks/工作/本周末.md", "2026-11-08 09:00"),
            ("Notebooks/读书/丁.md", "2026-11-04 10:00"),
        ])
        try s.write("Notebooks/工作/带标签.md", "---\ntags: [周报]\n---\n正文", modified: CLISandbox.date("2026-11-04 08:00"))
        try s.write(".folio/pins.json", #"["Notebooks/工作/丙.md"]"#)
        let week = ["--modified-since", "2026-11-02", "--modified-before", "2026-11-07"]

        let page = try s.run(["note", "list", "--notebook", "工作"] + week + ["--sort", "title", "--offset", "1", "--limit", "2", "--json"])
        let tagged = try s.run(["note", "list", "--tag", "周报"] + week + ["--json"])
        let pinned = try s.run(["note", "list", "--pinned"] + week + ["--json"])

        // In 工作 this week: 丙 (Pinned, first), then 带标签, 甲, 乙 by pinyin (dai, jia, yi).
        #expect(try titles(page) == ["带标签", "甲"], "\(page)")
        #expect(try page.json()["total"] == 4)
        #expect(try titles(tagged) == ["带标签"], "\(tagged)")
        #expect(try titles(pinned) == ["丙"], "\(pinned)")
    }

    @Test("置顶不改变修改时间：上个月的 Note 置顶后仍不在本周的区间里")
    func pinningDoesntChangeTheModificationTime() throws {
        let s = try sandbox(notes: [
            ("Notebooks/工作/本周.md", "2026-11-05 09:00"),
            ("Notebooks/工作/上月.md", "2026-10-20 09:00"),
        ])

        let pin = try s.run("note", "pin", "Notebooks/工作/上月.md", "--json")
        let r = try s.run("note", "list", "--modified-since", "7d", "--json")

        #expect(pin.exitCode == 0, "\(pin)")
        #expect(try titles(r) == ["本周"], "\(r)")
    }

    @Test("格式不对是 invalid_arguments（退出码 2），hint 里给出示例写法", arguments: [
        ["--modified-since", "yesterday"],
        ["--modified-since", "7m"],
        ["--modified-since", "7"],
        ["--modified-since", "1.5d"],
        ["--modified-since", "3y"],
        ["--modified-before", "2026-12-32"],
        ["--modified-before", "2026-2-1"],
        ["--modified-before", "2026-02-30"],
        ["--modified-before", "2026/11/01"],
    ])
    func malformedTimeIsInvalid(_ arguments: [String]) throws {
        let s = try sandbox(notes: [("Notebooks/工作/甲.md", "2026-11-05 09:00")])

        let r = try s.run(["note", "list"] + arguments + ["--json"])

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        #expect(r.stdout.isEmpty)
        let hint = try r.errorJSON()["error"]["hint"].string ?? ""
        #expect(hint.contains("--modified-since 7d") && hint.contains("2026-11-01"), "\(r)")
    }

    @Test("since 不早于 before（相等或更晚）是 invalid_arguments，hint 里给出示例写法", arguments: [
        ["--modified-since", "2026-11-02", "--modified-before", "2026-11-02"],
        ["--modified-since", "2026-11-03", "--modified-before", "2026-11-02"],
        ["--modified-since", "1d", "--modified-before", "2d"],
    ])
    func emptyRangeIsInvalid(_ arguments: [String]) throws {
        let s = try sandbox(notes: [("Notebooks/工作/甲.md", "2026-11-05 09:00")])

        let r = try s.run(["note", "list"] + arguments + ["--json"])

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
        #expect(try r.errorJSON()["error"]["hint"].string?.contains("--modified-before") == true, "\(r)")
    }

    @Test("--help 写明两个选项和它们接受的写法")
    func helpDescribesTheOptions() throws {
        let s = try CLISandbox()

        let r = try s.run("note", "list", "--help")

        #expect(r.exitCode == 0, "\(r)")
        for text in ["--modified-since", "--modified-before", "12h", "7d", "2w", "YYYY-MM-DD"] {
            #expect(r.stdout.contains(text), "\(text) missing from\n\(r)")
        }
    }
}
