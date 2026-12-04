import Foundation
import Testing
import FolioCore

@Suite("Vault 目录约定")
struct VaultLayoutTests {
    @Test("打开 Vault 时建好 Notebooks、Attachments、Books、.folio、.Trash 和 Inbox")
    func openingAVaultCreatesTheDirectoryLayout() throws {
        let t = try TestVault()

        for dir in ["Notebooks", "Attachments", "Books", ".folio", ".Trash", "Notebooks/收件箱"] {
            #expect(t.isDirectory(dir), "\(dir) should exist")
        }
    }
}
