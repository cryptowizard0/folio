import FolioCore
import Foundation
import Testing

/// The `folio` CLI and a running Folio.app on the same Vault (ADR 0002: the CLI is just another external editor).
/// Folio.app is played by a second `Vault` in this test process, opened on the sandbox's Vault with its own SQLite
/// index, and fed what its watcher would report via `reconcile(checkForChanges(), unsavedEdits:)`.
@Suite("folio CLI 与运行中的 Folio.app 跨进程协作")
struct CrossProcessTests {
    static let id = NoteID(path: "Notebooks/工作/周报.md")

    /// A sandbox with one Note (old modification time) and "Folio.app" with it already indexed.
    private func setUp() throws -> (CLISandbox, app: Vault) {
        let s = try CLISandbox()
        try s.write(Self.id.path, "# 周报\n\n- 写 CLI\n", modified: CLISandbox.date("2026-11-01 09:00"))
        let app = try Vault.openExisting(at: s.vault, indexURL: s.base.appending(path: "FolioApp/Index.sqlite"))
        try app.reconcile()
        return (s, app)
    }

    @Test("无未保存编辑：Folio.app 静默检测到 CLI 的改动和新建，重新读入，不生成 Conflict copy")
    func appPicksUpCLIWritesSilently() throws {
        let (s, app) = try setUp()

        let edit = try s.run("note", "edit", Self.id.path, "--append", "- Agent 加的")
        let create = try s.run("note", "create", "--notebook", "工作", "--title", "新笔记", "--body", "Agent 新建的")
        let changes = try app.reconcile(app.checkForChanges(), unsavedEdits: [:])

        #expect(edit.exitCode == 0, "\(edit)")
        #expect(create.exitCode == 0, "\(create)")
        #expect(Set(changes) == [.noteModified(Self.id), .noteAdded(NoteID(path: "Notebooks/工作/新笔记.md"))])
        #expect(try app.body(of: Self.id) == "# 周报\n\n- 写 CLI\n- Agent 加的\n")
        #expect(s.contents(of: s.url("Notebooks/工作")) == ["周报.md", "新笔记.md"])
    }

    @Test("有未保存编辑：Folio.app 保留本地稿，CLI 写入的版本另存为 Conflict copy，双方都不丢")
    func unsavedEditsKeepTheDraftAndMakeAConflictCopy() throws {
        let (s, app) = try setUp()
        let draft = "# 周报\n\n- 写 CLI\n- 用户在 Folio 里还没保存的\n"

        let edit = try s.run("note", "edit", Self.id.path, "--append", "- Agent 加的")
        let changes = try app.reconcile(app.checkForChanges(), unsavedEdits: [Self.id: draft])

        #expect(edit.exitCode == 0, "\(edit)")
        guard case .conflictCopyCreated(let copy, of: Self.id)? = changes.first, changes.count == 1 else {
            Issue.record("expected one Conflict copy, got \(changes)")
            return
        }
        #expect(copy.path.hasPrefix("Notebooks/工作/周报 (冲突 "))
        #expect(try s.read(Self.id.path) == draft)
        #expect(try s.read(copy.path) == "# 周报\n\n- 写 CLI\n- Agent 加的\n")
    }

    @Test("Folio.app 的监视器还没报告 CLI 的改动就保存：CLI 的版本另存为 Conflict copy")
    func appSaveBeforeItsWatcherFiresKeepsTheCLIVersion() throws {
        let (s, app) = try setUp()

        try s.run("note", "edit", Self.id.path, "--append", "- Agent 加的")
        try app.save("# 周报\n\n- 用户的版本\n", to: Self.id)

        let files = s.contents(of: s.url("Notebooks/工作"))
        #expect(files.count == 2, "\(files)")
        #expect(try s.read(Self.id.path) == "# 周报\n\n- 用户的版本\n")
        let copy = try #require(files.first { $0.hasPrefix("周报 (冲突 ") })
        #expect(try s.read("Notebooks/工作/\(copy)") == "# 周报\n\n- 写 CLI\n- Agent 加的\n")
    }

    @Test("CLI 带 --if-match 编辑时 Folio.app 已经保存过：revision_mismatch（退出码 4），用户的内容不被覆盖")
    func appSaveBetweenReadAndEditFailsTheEdit() throws {
        let (s, app) = try setUp()
        let read = try s.run("note", "get", Self.id.path, "--json").json()["revision"].string ?? ""

        try app.save("# 周报\n\n- 用户刚保存的\n", to: Self.id)
        let edit = try s.run("note", "edit", Self.id.path, "--append", "- Agent 加的", "--if-match", read, "--json")

        #expect(edit.exitCode == 4, "\(edit)")
        #expect(edit.errorCode == "revision_mismatch")
        #expect(try s.read(Self.id.path) == "# 周报\n\n- 用户刚保存的\n")
    }
}
