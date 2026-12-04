import Foundation
import Testing
import FolioCore
import FolioReader

@Suite("Reading position 与 Currently reading")
struct ReadingPositionTests {
    private func importPDF(_ t: TestVault, _ name: String, title: String, pages: Int = 3) throws -> Book {
        let source = t.downloads.appending(path: name)
        try TestBooks.pdf(at: source, title: title, pages: pages)
        return try t.vault.importBook(from: source).book
    }

    @Test("Reading position 写进这本 Book 自己的状态文件；重新打开 Vault 后读回同一位置")
    func theReadingPositionIsSavedInTheBooksStateFile() throws {
        let t = try TestVault()
        let book = try importPDF(t, "sicp.pdf", title: "SICP")
        #expect(try t.vault.openBook(book.id).position == nil)

        t.clock.advance(by: 60)
        try t.vault.saveReadingPosition(.page(127), of: book.id)

        let stateFile = ".folio/books/\(book.id.rawValue).json"
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: t.url(stateFile))) as? [String: Any]
        #expect(json?["position"] as? [String: Int] == ["page": 127])
        #expect(json?["finished"] as? Bool == false)
        #expect(json?["lastRead"] as? String == "2026-12-04T07:31:00Z")

        try t.reopen()
        let state = try t.vault.openBook(book.id)
        #expect(state.position == .page(127))
        #expect(try t.vault.bookState(of: book.id).position == .page(127))
    }

    @Test("EPUB 的 Reading position 记章节序号和章内进度")
    func anEPUBPositionIsASpineIndexAndProgression() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "book.epub")
        try TestBooks.epub(at: source, title: "书", author: "某人")
        let book = try t.vault.importBook(from: source).book

        try t.vault.saveReadingPosition(.epub(spine: 7, progression: 0.42), of: book.id)

        let json = try JSONSerialization.jsonObject(
            with: Data(contentsOf: t.url(".folio/books/\(book.id.rawValue).json"))) as? [String: Any]
        let position = try #require(json?["position"] as? [String: Any])
        #expect(position["spine"] as? Int == 7)
        #expect(position["progression"] as? Double == 0.42)
        try t.reopen()
        #expect(try t.vault.bookState(of: book.id).position == .epub(spine: 7, progression: 0.42))
    }

    @Test("在 Finder 里给书改名后，对账后仍是同一本 Book，Reading position 和 Finished 都不丢")
    func renamingABookKeepsItsReadingPosition() throws {
        let t = try TestVault()
        let book = try importPDF(t, "sicp.pdf", title: "SICP")
        try t.vault.saveReadingPosition(.page(42), of: book.id)
        try t.vault.setFinished(true, for: book.id)

        try FileManager.default.moveItem(at: t.url("Books/sicp.pdf"), to: t.url("Books/计算机程序的构造和解释.pdf"))
        try t.vault.reconcile(.paths(["Books/sicp.pdf", "Books/计算机程序的构造和解释.pdf"]))

        let renamed = try #require(try t.vault.books().first)
        #expect(try t.vault.books().count == 1)
        #expect(renamed.id == book.id)
        #expect(renamed.path == "Books/计算机程序的构造和解释.pdf")
        #expect(renamed.isFinished)
        #expect(try t.vault.openBook(renamed.id).position == .page(42))
    }

    @Test("Currently reading：打开过且未标 Finished 的 Book，按最后阅读时间倒序；没打开过的不算")
    func currentlyReadingListsOpenedUnfinishedBooksMostRecentFirst() throws {
        let t = try TestVault()
        let a = try importPDF(t, "a.pdf", title: "甲", pages: 1)
        let b = try importPDF(t, "b.pdf", title: "乙", pages: 2)
        _ = try importPDF(t, "c.pdf", title: "丙", pages: 3) // never opened
        #expect(try t.vault.currentlyReading().isEmpty)

        try t.vault.openBook(a.id)
        t.clock.advance(by: 60)
        try t.vault.saveReadingPosition(.page(1), of: b.id)
        #expect(try t.vault.currentlyReading().map(\.title) == ["乙", "甲"])

        t.clock.advance(by: 60)
        try t.vault.saveReadingPosition(.page(0), of: a.id)
        #expect(try t.vault.currentlyReading().map(\.title) == ["甲", "乙"])
        #expect(try t.vault.currentlyReading().first?.lastRead == t.clock.now)
    }

    @Test("标为 Finished 的 Book 离开 Currently reading；取消标记后回来；不改变最后阅读时间")
    func finishedBooksLeaveCurrentlyReadingUntilUnmarked() throws {
        let t = try TestVault()
        let a = try importPDF(t, "a.pdf", title: "甲", pages: 1)
        let b = try importPDF(t, "b.pdf", title: "乙", pages: 2)
        try t.vault.openBook(a.id)
        t.clock.advance(by: 60)
        try t.vault.openBook(b.id)

        t.clock.advance(by: 60)
        let finished = try t.vault.setFinished(true, for: b.id)

        #expect(finished.isFinished)
        #expect(try t.vault.currentlyReading().map(\.title) == ["甲"])
        #expect(try t.vault.books().first { $0.id == b.id }?.isFinished == true)
        try t.reopen()
        #expect(try t.vault.currentlyReading().map(\.title) == ["甲"])

        try t.vault.setFinished(false, for: b.id)

        #expect(try t.vault.currentlyReading().map(\.title) == ["乙", "甲"])
    }

    @Test("另一台设备同步来的状态文件（MVP 文档里的格式）在对账后生效")
    func aStateFileSyncedFromAnotherDeviceIsPickedUp() throws {
        let t = try TestVault()
        let source = t.downloads.appending(path: "book.epub")
        try TestBooks.epub(at: source, title: "书", author: nil)
        let book = try t.vault.importBook(from: source).book

        try t.write(".folio/books/\(book.id.rawValue).json", """
            { "position": { "spine": 7, "progression": 0.42 }, "lastRead": "2026-12-04T15:30:12+08:00", "finished": false }
            """)
        try t.vault.reconcile(.paths([".folio/books/\(book.id.rawValue).json"]))

        #expect(try t.vault.currentlyReading().map(\.id) == [book.id])
        #expect(try t.vault.currentlyReading().first?.lastRead == TestClock.date("2026-12-04 15:30:12"))
        #expect(try t.vault.bookState(of: book.id).position == .epub(spine: 7, progression: 0.42))
    }

    @Test("两台设备读不同的书，Reading position 互不覆盖；同步过来的状态在对账后反映到 Currently reading")
    func twoDevicesReadingDifferentBooksDoNotOverwriteEachOther() throws {
        let t = try TestVault()
        let a = try importPDF(t, "a.pdf", title: "甲", pages: 1)
        let b = try importPDF(t, "b.pdf", title: "乙", pages: 2)
        // A second Mac: same Vault folder (synced by iCloud), its own local index.
        let otherIndex = t.indexURL.deletingLastPathComponent().appending(path: "other-mac/index.sqlite")
        let otherMac = try Vault.open(at: t.root, indexURL: otherIndex, clock: t.clock.vaultClock)
        try otherMac.reconcile()

        try t.vault.saveReadingPosition(.page(0), of: a.id)
        t.clock.advance(by: 60)
        try otherMac.saveReadingPosition(.page(1), of: b.id)
        try t.vault.reconcile(.paths([".folio/books/\(b.id.rawValue).json"]))
        try otherMac.reconcile()

        for vault in [t.vault!, otherMac] {
            #expect(try vault.bookState(of: a.id).position == .page(0))
            #expect(try vault.bookState(of: b.id).position == .page(1))
            #expect(try vault.currentlyReading().map(\.title) == ["乙", "甲"])
        }
    }
}
