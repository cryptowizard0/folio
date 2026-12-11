import Foundation
import Testing
import FolioCore

/// The term index's schema upgrade (#32). Ranking, exclusions and addressing are covered by the CLI's black-box
/// tests (`NoteRelatedTests`).
@Suite("相似 Note：词项索引的升级")
struct RelatedNotesTests {
    @Test("升级前建好的 CLI 索引（还没有词项索引）：打开时升级，下一次对账重建，related 能找到全部 Note")
    func anIndexFromBeforeTheTermIndexIsRebuilt() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周会.md", "周五团队做了复盘，重点讨论架构")
        try t.write("Notebooks/读书/心得.md", "架构调整之后，下个月再复盘一次")
        let indexURL = t.indexURL.deletingLastPathComponent().appending(path: "cli/index.sqlite")
        let before = try Vault.openExisting(at: t.root, indexURL: indexURL, clock: t.clock.vaultClock)
        try before.reconcile(before.checkForChanges())

        let upgraded = try Vault.openExisting(
            at: t.root, indexURL: indexURL, clock: t.clock.vaultClock, indexesTerms: true)
        try upgraded.reconcile(upgraded.checkForChanges())

        let related = try upgraded.relatedNotes(to: NoteID(path: "Notebooks/工作/周会.md"))
        #expect(related.map(\.note.id.path) == ["Notebooks/读书/心得.md"])
    }
}
