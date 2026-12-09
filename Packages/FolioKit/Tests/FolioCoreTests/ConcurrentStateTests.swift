import Foundation
import Testing
import FolioCore

/// Several processes (Folio.app, parallel `folio` runs) changing the Vault's shared state files at once: each is
/// a separate `Vault` on the same folder with its own index, so nothing but file coordination keeps them apart.
@Suite("多个进程同时改 Pinned、Trash 和 Book 状态不丢更新")
struct ConcurrentStateTests {
    static let count = 16

    @Test("多个进程同时各置顶一篇 Note：全部都是 Pinned")
    func concurrentPinsAreAllKept() throws {
        let t = try TestVault()
        for i in 0..<Self.count { try t.write("Notebooks/工作/\(i).md", "x") }
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            try vaults[i].setPinned(true, for: NoteID(path: "Notebooks/工作/\(i).md"))
        }

        try t.vault.reconcile()
        #expect(try t.vault.notes(in: .allNotes).filter(\.isPinned).count == Self.count)
    }

    @Test("多个进程同时各删一篇 Note：每篇都在 Trash 里，都能恢复")
    func concurrentDeletesAreAllInTheTrash() throws {
        let t = try TestVault()
        for i in 0..<Self.count { try t.write("Notebooks/工作/\(i).md", "\(i)") }
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }
        for vault in vaults { try vault.reconcile() }

        try concurrently(Self.count) { i in
            try vaults[i].delete(NoteID(path: "Notebooks/工作/\(i).md"))
        }

        let items = try t.vault.trashItems()
        try #require(Set(items.map(\.name)) == Set((0..<Self.count).map(String.init)))
        try concurrently(Self.count) { i in
            try vaults[i].restore(items[i].id)
        }
        #expect(try t.vault.trashItems().isEmpty)
        #expect(try t.files(in: "Notebooks/工作").count == Self.count)
    }

    @Test("两个进程同时改同一本 Book 的状态（一个记 Reading position，一个标 Finished）：两项都留下")
    func concurrentBookStateChangesAreBothKept() throws {
        let t = try TestVault()
        try TestBooks.pdf(at: t.downloads.appending(path: "a.pdf"), title: "甲", pages: 50)
        guard case .added(let book) = try t.vault.importBook(from: t.downloads.appending(path: "a.pdf")) else {
            Issue.record("not imported"); return
        }
        let reader = try t.openAnother("reader")
        let marker = try t.openAnother("marker")
        try reader.reconcile()
        try marker.reconcile()

        for round in 0..<Self.count {
            try marker.setFinished(false, for: book.id)
            try concurrently(2) { i in
                if i == 0 { try reader.saveReadingPosition(.page(round), of: book.id) }
                else { try marker.setFinished(true, for: book.id) }
            }
            let state = try t.vault.bookState(of: book.id)
            #expect(state.position == .page(round) && state.finished, "round \(round)")
        }
    }
}
