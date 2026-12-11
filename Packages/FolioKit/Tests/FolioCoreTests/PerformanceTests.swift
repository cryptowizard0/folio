import Foundation
import Testing
import FolioCore
import Synchronization

/// Ticket #8: performance targets checked at the Vault interface on a 10,000-Note Vault made by
/// `scripts/generate-vault.swift`. Off by default because building and indexing the Vault takes a while;
/// run with `FOLIO_PERF=1 swift test --filter Performance` (CI sets `FOLIO_PERF=1`). See docs/dev/perf.md.
@Suite("性能（1 万篇 Note）", .serialized, .enabled(if: LargeVault.isEnabled, "set FOLIO_PERF=1 to run"))
struct PerformanceTests {
    /// Spec #1 user story 55.
    static let searchBudget: Duration = .milliseconds(100)

    @Test(
        "1 万篇 Note 的 Vault 上，搜索在 100ms 内返回（中文、英文、1–2 个字的短查询、没有结果的查询）",
        arguments: ["全文搜索", "红烧肉的关键", "trigram", "Swift", "搜索", "搜", "的", "龘", "不存在的词语"])
    func searchIsFastOnTenThousandNotes(query: String) throws {
        let vault = try LargeVault.shared.get()

        let results = try vault.search(query) // warm-up (SQLite page cache), like a user's second keystroke
        let time = try LargeVault.median(of: 5) { _ in _ = try vault.search(query) }

        if !["龘", "不存在的词语"].contains(query) { #expect(!results.notes.isEmpty) }
        #expect(time <= Self.searchBudget, "search(\"\(query)\") took \(time)")
    }

    /// Spec #1 user story 86, at the Vault layer: what the app's worker runs when the user picks another Note
    /// after typing in the open one (save it, then check its download state and read the next one).
    @Test("1 万篇 Note 的 Vault 上，从编辑过的 Note 切换到另一篇（保存 + 读取）在 50ms 内")
    func switchingFromAnEditedNoteIsFast() throws {
        let vault = try LargeVault.shared.get()
        let notes = try vault.notes(in: .allNotes)
        let pairs = (0..<9).map { i in (notes[i * 997].id, notes[i * 997 + 1].id) }

        let time = try LargeVault.median(of: pairs.count) { i in
            let (edited, next) = pairs[i]
            let body = try vault.body(of: edited)
            defer { _ = try? vault.save(body, to: edited) }
            try vault.save(body + "\n补一句。", to: edited)
            _ = vault.downloadState(of: next)
            _ = try vault.body(of: next)
        }

        #expect(time <= .milliseconds(50), "switching took \(time)")
    }

    /// Spec #1 user story 86 while the app catches up after launch or becoming active: the check for changes runs
    /// beside the worker's serial queue, so switching Notes isn't held up by it, and the reconcile it hands to the
    /// queue afterwards is short.
    @Test("1 万篇 Note 的 Vault 上，切回 App 时检查外部改动：检查期间切换 Note 仍在 50ms 内，之后排进 worker 的对账也在 50ms 内")
    func checkingForChangesDoesNotHoldUpNoteSwitches() throws {
        let vault = try LargeVault.shared.get()
        let ids = try vault.notes(in: .allNotes).map(\.id)
        let switches = NoteSwitches()
        let group = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: group) { switches.run(over: ids, in: vault) }

        let scope = try vault.checkForChanges()
        switches.stop()
        group.wait()
        let reconcile = try ContinuousClock().measure { _ = try vault.reconcile(scope) }

        let times = switches.times
        #expect(times.count >= 10, "only \(times.count) switches ran during the check")
        let p95 = times.sorted()[min(times.count - 1, times.count * 95 / 100)]
        #expect(p95 <= .milliseconds(50), "switching during the check: p95 \(p95) over \(times.count) switches")
        #expect(reconcile <= .milliseconds(50), "reconciling what the check found took \(reconcile)")
    }

    /// First launch on a Mac with no index yet (or after the index was thrown away): the lists fill in once
    /// the background reconcile has read every Note. No spec target; this guards against indexing going
    /// quadratic in the number of Notes (each Note's index write must not scan every other Note).
    /// The limit is loose because CI runners are about 3× slower than a Mac (16.5 s here, 43–60 s on CI); the
    /// quadratic version took 43.7 s here, about 130 s on CI, so 90 s still catches it.
    @Test("没有索引时，1 万篇 Note 的 Vault 在 90 秒内建好索引")
    func indexingTenThousandNotesFromScratch() throws {
        let indexURL = FileManager.default.temporaryDirectory.appending(path: "FolioPerf-\(UUID().uuidString)/index.sqlite")
        defer { try? FileManager.default.removeItem(at: indexURL.deletingLastPathComponent()) }
        let vault = try Vault.open(at: try LargeVault.root.get(), indexURL: indexURL)

        var changes: [VaultChange] = []
        let time = try ContinuousClock().measure { changes = try vault.reconcile() }

        #expect(changes.count == LargeVault.noteCount)
        #expect(try vault.notes(in: .allNotes).count == LargeVault.noteCount)
        #expect(time <= .seconds(90), "indexing took \(time)")
    }

    /// Spec #26 user story 59: `folio note related` returns within a few seconds on 10,000 Notes. Timed is what
    /// the command does: the incremental sync (nothing changed), then ranking against the term index.
    /// Debug build here: ranking 0.4 s, with the sync 1.8 s (most of it the sync's look at every file). The limits
    /// leave room for CI runners, about 3× slower.
    @Test("1 万篇 Note 的 Vault 上，找相似 Note（含对账）在 6 秒内返回，其中排序本身在 2 秒内")
    func relatedNotesIsFastOnTenThousandNotes() throws {
        let vault = try LargeVault.withTerms.get()
        let notes = try vault.notes(in: .allNotes)
        let sources = (0..<9).map { notes[$0 * 997].id }

        _ = try vault.relatedNotes(to: sources[0]) // warm-up (SQLite page cache)
        var found = 0
        let ranking = try LargeVault.median(of: sources.count) { i in
            found += try vault.relatedNotes(to: sources[i]).count
        }
        let whole = try ContinuousClock().measure {
            try vault.reconcile(vault.checkForChanges(), resolvingICloudConflicts: false)
            _ = try vault.relatedNotes(to: sources[0])
        }

        #expect(found > 0)
        #expect(ranking <= .seconds(2), "relatedNotes took \(ranking)")
        #expect(whole <= .seconds(6), "sync + relatedNotes took \(whole)")
    }
}

/// Switches Notes (download state, then body: what the app's worker runs) over and over on another thread until
/// stopped, timing each switch.
final class NoteSwitches: Sendable {
    private let stopped = Atomic<Bool>(false)
    private let samples = Mutex<[Duration]>([])

    var times: [Duration] { samples.withLock { $0 } }

    func stop() { stopped.store(true, ordering: .releasing) }

    func run(over ids: [NoteID], in vault: Vault) {
        let clock = ContinuousClock()
        var i = 0
        while !stopped.load(ordering: .acquiring) {
            let id = ids[(i * 997) % ids.count]
            i += 1
            let time = clock.measure {
                _ = vault.downloadState(of: id)
                _ = try? vault.body(of: id)
            }
            samples.withLock { $0.append(time) }
        }
    }
}

/// The 10,000-Note Vault, generated once per machine into the temp directory (and reused by later runs),
/// opened and reconciled once per test process.
enum LargeVault {
    static let noteCount = 10_000
    static var isEnabled: Bool { ProcessInfo.processInfo.environment["FOLIO_PERF"] == "1" }

    private static let base = FileManager.default.temporaryDirectory
        .appending(path: "FolioPerf-\(noteCount)-v1", directoryHint: .isDirectory)

    /// The Vault folder (generated on first use). macOS deletes temp files it hasn't seen used for a few days, which
    /// can leave a Vault with only some of its Notes: the tests then index past the end of the Note list. Such a
    /// Vault, and its index, are generated again.
    static let root: Result<URL, any Error> = Result {
        let root = base.appending(path: "Vault", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: root.path), markdownFileCount(in: root) != noteCount {
            try FileManager.default.removeItem(at: base)
        }
        if !FileManager.default.fileExists(atPath: root.path) { try generate(into: root) }
        return root
    }

    private static func markdownFileCount(in root: URL) -> Int {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        return files?.reduce(0) { count, file in count + ((file as? URL)?.pathExtension == "md" ? 1 : 0) } ?? 0
    }

    /// The Vault, opened with an index kept next to it (so later runs start from an up-to-date index) and reconciled.
    static let shared: Result<Vault, any Error> = Result {
        let vault = try Vault.open(at: try root.get(), indexURL: base.appending(path: "Index/index.sqlite"))
        try vault.reconcile()
        return vault
    }

    /// The Vault opened like the CLI opens it (`openExisting`, with the term index), with its own index kept next
    /// to it, and reconciled.
    static let withTerms: Result<Vault, any Error> = Result {
        let vault = try Vault.openExisting(
            at: try root.get(), indexURL: base.appending(path: "CLIIndex/index.sqlite"), indexesTerms: true)
        try vault.reconcile(vault.checkForChanges(), resolvingICloudConflicts: false)
        return vault
    }

    /// Runs the generator script into a scratch folder, then moves it into place, so an interrupted run
    /// never leaves a half-built Vault behind.
    private static func generate(into root: URL) throws {
        let script = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() // FolioKit
            .deletingLastPathComponent().deletingLastPathComponent() // repo root
            .appending(path: "scripts/generate-vault.swift")
        let scratch = root.deletingLastPathComponent().appending(path: "Vault-\(UUID().uuidString)")
        try? FileManager.default.removeItem(at: scratch)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["swift", script.path, scratch.path, "--notes", String(noteCount)]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "generate-vault.swift failed"])
        }
        try FileManager.default.moveItem(at: scratch, to: root)
    }

    /// The median duration of `runs` calls.
    static func median(of runs: Int, _ body: (Int) throws -> Void) rethrows -> Duration {
        let clock = ContinuousClock()
        var times: [Duration] = []
        for run in 0..<runs {
            times.append(try clock.measure { try body(run) })
        }
        return times.sorted()[runs / 2]
    }
}
