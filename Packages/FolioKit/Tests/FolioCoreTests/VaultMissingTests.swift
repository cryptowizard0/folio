import Foundation
import Testing
import FolioCore

@Suite("Vault 在运行中不见了")
struct VaultMissingTests {
    @Test("Vault 文件夹被移走后，对账报 Vault 不见了，索引不清空，列表照旧")
    func reconcilingAMissingVaultKeepsTheIndex() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.vault.reconcile()
        try moveVaultAway(t)

        #expect(throws: VaultError.vaultMissing) { try t.vault.reconcile() }
        #expect(throws: VaultError.vaultMissing) { try t.vault.reconcile(.paths(["Notebooks/工作"])) }
        #expect(throws: VaultError.vaultMissing) { try t.vault.checkForChanges() }
        #expect(try t.vault.notes(in: .allNotes).map(\.title) == ["周报"])
    }

    @Test("Vault 里的 Notebooks 文件夹不见了：对账同样报 Vault 不见了，不清空列表")
    func aMissingNotebooksFolderCountsAsAMissingVault() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.vault.reconcile()
        try t.remove("Notebooks")

        #expect(throws: VaultError.vaultMissing) { try t.vault.reconcile() }
        #expect(try t.vault.notes(in: .allNotes).count == 1)
    }

    @Test("Vault 文件夹被移走后，新建 Note、新建 Notebook、移动 Note、恢复 Trash 都报 Vault 不见了，不在原位置重建文件夹")
    func changesDontRecreateAMissingVault() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "x")
        try t.write("Notebooks/工作/月报.md", "y")
        try t.vault.reconcile()
        let trashed = try t.vault.delete(NoteID(path: "Notebooks/工作/月报.md"))
        try moveVaultAway(t)

        #expect(throws: VaultError.vaultMissing) { try t.vault.createNote(in: .allNotes) }
        #expect(throws: VaultError.vaultMissing) { try t.vault.createNote(in: .notebook("工作")) }
        #expect(throws: VaultError.vaultMissing) { try t.vault.createNotebook(named: "新") }
        #expect(throws: VaultError.vaultMissing) { try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "收件箱") }
        #expect(throws: VaultError.vaultMissing) { try t.vault.restore(trashed.id) }
        #expect(!FileManager.default.fileExists(atPath: t.root.path))
    }

    @Test("打开一个不存在的文件夹作为 Vault 会报 Vault 不见了，不会凭空建出来")
    func openingAMissingFolderFails() throws {
        let t = try TestVault()
        try moveVaultAway(t)

        #expect(throws: VaultError.vaultMissing) { try t.reopen() }
        #expect(!FileManager.default.fileExists(atPath: t.root.path))
    }

    private func moveVaultAway(_ t: TestVault) throws {
        try FileManager.default.moveItem(at: t.root, to: t.root.deletingLastPathComponent().appending(path: "Moved"))
    }
}
