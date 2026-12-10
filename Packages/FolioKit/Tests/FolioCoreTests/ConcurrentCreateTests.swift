import Foundation
import Testing
import FolioCore

/// Several processes creating, moving or restoring files under the same name at once: each is a separate `Vault`
/// on the same folder with its own index. The later writer must never replace the earlier one's file; it takes the
/// next free number suffix instead.
@Suite("多个进程同时新建或落位同名文件不互相覆盖")
struct ConcurrentCreateTests {
    static let count = 12

    @Test("新建文件时目标已存在：报文件已存在，原文件不动")
    func creatingOverAnExistingFileFails() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "原来的")

        #expect {
            try CoordinatedFiles().create(Data("新的".utf8), at: t.url("Notebooks/工作/周报.md"))
        } throws: { ($0 as? CocoaError)?.code == .fileWriteFileExists }
        #expect(try t.read("Notebooks/工作/周报.md") == "原来的")
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.url("Notebooks/工作").path) == ["周报.md"])
    }

    @Test("新建文件：目标不存在时写入，缺的文件夹一并建好")
    func creatingANewFile() throws {
        let t = try TestVault()

        try CoordinatedFiles().create(Data("新的".utf8), at: t.url("Notebooks/新/周报.md"))

        #expect(try t.read("Notebooks/新/周报.md") == "新的")
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.url("Notebooks/新").path) == ["周报.md"])
    }

    @Test("同时新建同名 Note：每篇各自落位、加不同的数字后缀，正文都在")
    func concurrentNotesWithTheSameTitleAreAllKept() throws {
        let t = try TestVault()
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].createNote(in: .notebook("收件箱"), title: "周报", body: "第 \(i) 份")
        }

        let files = try t.files(in: "Notebooks/收件箱")
        #expect(files.count == Self.count)
        #expect(files.contains("周报.md"))
        let bodies = try Set(files.map { try t.read("Notebooks/收件箱/\($0)") })
        #expect(bodies == Set((0..<Self.count).map { "第 \($0) 份" }))
    }

    @Test("同一分钟里同时新建 Untitled note：每篇各自落位")
    func concurrentUntitledNotesAreAllKept() throws {
        let t = try TestVault()
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].createNote(in: .allNotes)
        }

        #expect(try t.files(in: "Notebooks/收件箱").count == Self.count)
    }

    @Test("几个进程同时为同一篇 Note 存 Conflict copy：每份都在，不互相覆盖")
    func concurrentConflictCopiesAreAllKept() throws {
        let t = try TestVault()
        let id = NoteID(path: "Notebooks/工作/周报.md")
        try t.write(id.path, "旧", modified: TestClock.date("2026-11-01 09:00:00"))
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }
        for vault in vaults { try vault.reconcile() }
        try t.write(id.path, "外部改的", modified: TestClock.date("2026-12-04 15:00:00"))

        try concurrently(Self.count) { i in
            try vaults[i].reconcile(.paths([id.path]), unsavedEdits: [id: "进程 \(i) 没存的"])
        }

        let copies = try t.files(in: "Notebooks/工作").filter { $0.hasPrefix("周报 (冲突 2026-12-04 15.30)") }
        #expect(copies.count == Self.count)
    }

    @Test("同时添加 Attachment：每个文件各自落位，内容都在")
    func concurrentAttachmentsAreAllKept() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "")
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].addAttachment(Data("图 \(i)".utf8), fileExtension: "png", to: NoteID(path: "Notebooks/工作/周报.md"))
        }

        let files = try t.files(in: "Attachments")
        #expect(Set(try files.map { try t.read("Attachments/\($0)") }) == Set((0..<Self.count).map { "图 \($0)" }))
    }

    @Test("同时把不同 Notebook 里的同名 Note 移进同一个 Notebook：都在，各有后缀")
    func concurrentMovesIntoTheSameNotebookAreAllKept() throws {
        let t = try TestVault()
        for i in 0..<Self.count { try t.write("Notebooks/来源\(i)/周报.md", "\(i)") }
        try t.mkdir("Notebooks/目标")
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].move(NoteID(path: "Notebooks/来源\(i)/周报.md"), to: "目标")
        }

        let files = try t.files(in: "Notebooks/目标")
        #expect(Set(try files.map { try t.read("Notebooks/目标/\($0)") }) == Set((0..<Self.count).map(String.init)))
    }

    @Test("同时把同一 Notebook 里的不同 Note 改成同一个 Title：都在，各有后缀")
    func concurrentRenamesToTheSameTitleAreAllKept() throws {
        let t = try TestVault()
        for i in 0..<Self.count { try t.write("Notebooks/工作/草稿\(i).md", "\(i)") }
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].rename(NoteID(path: "Notebooks/工作/草稿\(i).md"), to: "周报")
        }

        let files = try t.files(in: "Notebooks/工作")
        #expect(files.count == Self.count)
        #expect(files.allSatisfy { $0.hasPrefix("周报") })
        #expect(Set(try files.map { try t.read("Notebooks/工作/\($0)") }) == Set((0..<Self.count).map(String.init)))
    }

    @Test("同时从 Trash 恢复几篇原来同名的 Note：都回到原 Notebook，各有后缀")
    func concurrentRestoresOfTheSameTitleAreAllKept() throws {
        let t = try TestVault()
        var items: [TrashItem] = []
        for i in 0..<Self.count {
            try t.write("Notebooks/工作/周报.md", "\(i)")
            try t.vault.reconcile()
            items.append(try t.vault.delete(NoteID(path: "Notebooks/工作/周报.md")))
            t.clock.advance(by: 1)
        }
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }
        let restoring = items

        try concurrently(Self.count) { i in
            _ = try vaults[i].restore(restoring[i].id)
        }

        let files = try t.files(in: "Notebooks/工作")
        #expect(Set(try files.map { try t.read("Notebooks/工作/\($0)") }) == Set((0..<Self.count).map(String.init)))
    }

    @Test("同时导入几本文件名相同、内容不同的 Book：都上书架，文件各有后缀")
    func concurrentImportsWithTheSameFileNameAreAllKept() throws {
        let t = try TestVault()
        let sources = try (0..<Self.count).map { i -> URL in
            let url = t.downloads.appending(path: "\(i)/书.pdf")
            try TestBooks.pdf(at: url, title: "书 \(i)", pages: i + 1)
            return url
        }
        let vaults = try (0..<Self.count).map { try t.openAnother("process-\($0)") }

        try concurrently(Self.count) { i in
            _ = try vaults[i].importBook(from: sources[i])
        }

        #expect(try t.files(in: "Books").count == Self.count)
        try t.vault.reconcile()
        #expect(Set(try t.vault.books().map(\.title)) == Set((0..<Self.count).map { "书 \($0)" }))
    }
}
