import Foundation
import Testing
import FolioCore

@Suite("打开已有的 Vault（不建目录）")
struct OpenExistingVaultTests {
    @Test("文件夹里没有 Notebooks/：报 Vault 不见了，一个目录也不建")
    func aFolderWithoutNotebooksIsNotAVault() throws {
        let t = try TestVault()
        let folder = t.root.deletingLastPathComponent().appending(path: "NotAVault", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        #expect(throws: VaultError.vaultMissing) {
            try Vault.openExisting(at: folder, indexURL: t.indexURL.deletingLastPathComponent().appending(path: "other.sqlite"))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test("文件夹根本不存在：报 Vault 不见了，不会凭空建出来")
    func aMissingFolderIsNotCreated() throws {
        let t = try TestVault()
        let folder = t.root.deletingLastPathComponent().appending(path: "Typo", directoryHint: .isDirectory)

        #expect(throws: VaultError.vaultMissing) {
            try Vault.openExisting(at: folder, indexURL: t.indexURL.deletingLastPathComponent().appending(path: "other.sqlite"))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test("只有 Notebooks/ 的 Vault 能打开并列出 Note，缺的 Inbox、Attachments 等目录不会被补建")
    func anExistingVaultOpensWithoutAddingFolders() throws {
        let t = try TestVault()
        let folder = t.root.deletingLastPathComponent().appending(path: "Minimal", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "Notebooks/工作"), withIntermediateDirectories: true)
        try Data("正文".utf8).write(to: folder.appending(path: "Notebooks/工作/周报.md"))

        let vault = try Vault.openExisting(at: folder, indexURL: t.indexURL.deletingLastPathComponent().appending(path: "other.sqlite"))
        try vault.reconcile()

        #expect(try vault.notes(in: .allNotes).map(\.title) == ["周报"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Notebooks"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "Notebooks").path) == ["工作"])
    }
}
