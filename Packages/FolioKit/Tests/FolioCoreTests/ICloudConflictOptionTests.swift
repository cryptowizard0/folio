import Foundation
import Testing
import FolioCore

@Suite("对账时不自动解决 iCloud 冲突（CLI）")
struct ICloudConflictOptionTests {
    @Test("不自动解决时：对账只报告有未解决冲突的 Note，不生成 Conflict copy，文件和正文都不变")
    func reconcilingWithoutResolvingOnlyReportsConflicts() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "当前版本")
        try t.write("Notebooks/工作/月报.md", "x")
        try t.vault.reconcile()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        t.setHasICloudConflicts(id.path)

        let changes = try t.vault.reconcile(.everything, resolvingICloudConflicts: false)

        #expect(changes == [.iCloudConflictUnresolved(id)])
        #expect(try t.files(in: "Notebooks/工作") == ["周报.md", "月报.md"])
        #expect(try t.read(id.path) == "当前版本")
    }

    @Test("冲突没人解决之前，每次检查和对账都会再报一次，便于统计未解决冲突的文件数")
    func unresolvedConflictsAreReportedEveryTime() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/生活/日记.md", "y")
        try t.vault.reconcile()
        t.setHasICloudConflicts("Notebooks/工作/周报.md")
        t.setHasICloudConflicts("Notebooks/生活/日记.md")
        try t.vault.reconcile(.everything, resolvingICloudConflicts: false)

        let changes = try t.vault.reconcile(t.vault.checkForChanges(), resolvingICloudConflicts: false)

        #expect(Set(changes) == [
            .iCloudConflictUnresolved(NoteID(path: "Notebooks/工作/周报.md")),
            .iCloudConflictUnresolved(NoteID(path: "Notebooks/生活/日记.md")),
        ])
    }

    @Test("有冲突的 Note 在磁盘上也改了：照常读入新内容，同时报告冲突")
    func aConflictedNoteThatChangedIsStillReadIn() throws {
        let t = try TestVault()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "旧", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.vault.reconcile()
        try t.write(id.path, "新", modified: TestClock.date("2026-12-01 09:00:00"))
        t.setHasICloudConflicts(id.path)

        let changes = try t.vault.reconcile(.paths([id.path]), resolvingICloudConflicts: false)

        #expect(Set(changes) == [.iCloudConflictUnresolved(id), .noteModified(id)])
        #expect(try t.vault.notes(in: .allNotes).first?.snippet == "新")
    }
}
