import Foundation
import Testing

@Suite("folio status 与 folio sync")
struct StatusAndSyncTests {
    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write("Notebooks/收件箱/随手记.md", "x")
        try s.write("Notebooks/工作/周报.md", "x")
        try s.write("Notebooks/工作/2026/计划.md", "x")
        try s.write("Notebooks/读书/人类简史.md", "x")
        try s.addPDFBook("sicp", title: "SICP")
        try s.write(".Trash/20261101-090000 旧/旧.md", "x")
        try s.write(".Trash/manifest.json", """
            {"version": 1, "items": [{"id": "20261101-090000 旧", "kind": "note", "originalPath": "Notebooks/工作/旧.md", "deletedAt": "2026-11-01T09:00:00Z"}]}
            """)
        return s
    }

    @Test("status 一次给出 Vault 路径、各 Notebook 的 Note 数、Book 与 Trash 数、iCloud 状态和索引状态")
    func status() throws {
        let s = try sandbox()
        s.environment["FOLIO_TEST_ICLOUD_NOT_DOWNLOADED"] = "Notebooks/读书/人类简史.md\nBooks/sicp.pdf"
        s.environment["FOLIO_TEST_ICLOUD_CONFLICTS"] = "Notebooks/工作/周报.md"

        let r = try s.run("status", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["vault"]["path"] == .string(s.vault.path))
        #expect(j["vault"]["source"] == "environment")
        #expect(j["notebooks"].array.map { $0["name"].string } == ["收件箱", "读书", "工作"])
        #expect(j["notebooks"].array.map { $0["notes"].int } == [1, 1, 2])
        #expect(j["notebooks"][0]["isInbox"] == true)
        #expect(j["notes"] == 4)
        #expect(j["books"] == 1)
        #expect(j["trash"] == 1)
        #expect(j["iCloud"]["notDownloaded"] == 2)
        #expect(j["iCloud"]["unresolvedConflicts"] == 1)
        #expect(j["index"]["path"].string?.hasPrefix(s.indexDirectory.path) == true)
        #expect(j["index"]["synced"] == true)
        #expect(j["index"]["pendingChanges"] == 0)
    }

    @Test("status --no-sync 不对账也不检查外部改动：计数来自旧索引，待对账的改动数报为未知（null）")
    func statusWithoutSync() throws {
        let s = try sandbox()
        try s.run("sync")
        try s.write("Notebooks/工作/新.md", "x")
        try s.write("Notebooks/读书/又一篇.md", "x")

        let r = try s.run("status", "--no-sync", "--json")
        let human = try s.run("status", "--no-sync")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["notes"] == 4)
        #expect(try r.json()["index"]["synced"] == false)
        #expect(try r.json()["index"]["pendingChanges"] == .null)
        #expect(human.stdout.contains("not synced; pending changes unknown"), "\(human)")
    }

    @Test("status 不解决 iCloud 冲突，也不在 Vault 里写任何文件")
    func statusWritesNothing() throws {
        let s = try sandbox()
        s.environment["FOLIO_TEST_ICLOUD_CONFLICTS"] = "Notebooks/工作/周报.md"
        let before = s.contents(of: s.vault)

        try s.run("status")

        #expect(s.contents(of: s.vault) == before)
    }

    @Test("人类可读的 status")
    func statusHumanReadable() throws {
        let s = try sandbox()

        let r = try s.run("status")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains(s.vault.path))
        #expect(r.stdout.contains("工作"))
    }

    @Test("sync 增量对账并报告新增、修改、删除的 Note 数；之后 --no-sync 查询看到最新结果")
    func sync() throws {
        let s = try sandbox()
        let first = try s.run("sync", "--json")
        try s.write("Notebooks/工作/新.md", "x")
        try s.write("Notebooks/工作/周报.md", "改过了", modified: CLISandbox.date("2026-12-01 09:00"))
        try FileManager.default.removeItem(at: s.url("Notebooks/收件箱/随手记.md"))

        let r = try s.run("sync", "--json")
        let list = try s.run("note", "list", "--no-sync", "--json")

        #expect(try first.json()["added"] == 4, "\(first)")
        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["added"] == 1)
        #expect(try r.json()["modified"] == 1)
        #expect(try r.json()["removed"] == 1)
        #expect(try r.json()["unresolvedConflicts"] == 0)
        #expect(try list.json()["total"] == 4)
    }

    @Test("sync 上报但不解决 iCloud 冲突")
    func syncReportsConflicts() throws {
        let s = try sandbox()
        s.environment["FOLIO_TEST_ICLOUD_CONFLICTS"] = "Notebooks/工作/周报.md"

        let r = try s.run("sync", "--json")

        #expect(try r.json()["unresolvedConflicts"] == 1, "\(r)")
        #expect(!s.contents(of: s.url("Notebooks/工作")).contains { $0.contains("冲突") })
    }

    @Test("Vault 缺失时 status 报 vault_missing")
    func statusWithoutVault() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("status", "--json")

        #expect(r.exitCode == 6, "\(r)")
    }
}
