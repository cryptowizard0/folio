// DEV-ONLY (ticket #8): times the Vault-layer work behind the spec's performance targets on a Vault made by
// scripts/generate-vault.swift. Build it optimized and run it in a fresh process per measurement:
//
//   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build -c release --product FolioPerf
//   .build/release/FolioPerf <vault> <index.sqlite> [--rebuild]
//
// --rebuild deletes the index first (first launch on a new Mac). Without it, the index left by the last run is used
// (every later launch). Method and results: docs/perf.md.
import FolioCore
import Foundation

let clock = ContinuousClock()

func ms(_ d: Duration) -> String {
    String(format: "%.1f ms", Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000)
}

@discardableResult
func time<T>(_ label: String, _ body: () throws -> T) rethrows -> T {
    var result: T?
    let d = try clock.measure { result = try body() }
    print("\(label.padding(toLength: 44, withPad: " ", startingAt: 0)) \(ms(d))")
    return result!
}

/// Prints the median, p95 and max of `samples`.
func summary(_ label: String, _ samples: [Duration]) {
    let s = samples.sorted()
    let p95 = s[min(s.count - 1, Int(Double(s.count) * 0.95))]
    print("\(label.padding(toLength: 44, withPad: " ", startingAt: 0)) median \(ms(s[s.count / 2]))  p95 \(ms(p95))  max \(ms(s.last!))  (n=\(s.count))")
}

func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: FolioPerf <vault> <index.sqlite> [--rebuild]")
    exit(64)
}
let root = URL(filePath: args[1], directoryHint: .isDirectory)
let indexURL = URL(filePath: args[2])
if args.contains("--rebuild") {
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: indexURL.path + suffix) }
}

// Launch: open, then show the lists from the index (AppStore.open does this before the UI is ready).
let vault = try time("Vault.open") { try Vault.open(at: root, indexURL: indexURL) }
let notebooks = try time("notebooks()") { try vault.notebooks() }
let all = try time("notes(.allNotes, .modified)") { try vault.notes(in: .allNotes) }
print("  → \(notebooks.count) Notebooks, \(all.count) Notes in the index; resident \(Int(residentMB())) MB")
// Then catch up with the disk in the background (all 10k files on a fresh index).
let changes = try time("reconcile(.everything)") { try vault.reconcile() }
print("  → \(changes.count) changes; resident \(Int(residentMB())) MB")
let listed = try time("notes(.allNotes, .modified) after reconcile") { try vault.notes(in: .allNotes) }
try time("notes(.allNotes, .title)") { try vault.notes(in: .allNotes, sortedBy: .title) }
try time("notes(.notebook(\"工作\"))") { try vault.notes(in: .notebook("工作")) }
try time("trashItems()") { try vault.trashItems() }
try time("reconcile(.everything), nothing changed") { try vault.reconcile() }

// Switching Notes: what AppStore.select runs on the Vault worker (download state, then the body).
var rng = SystemRandomNumberGenerator()
let picks = (0..<200).map { _ in listed.randomElement(using: &rng)!.id }
var switches: [Duration] = []
for id in picks {
    switches.append(try clock.measure {
        _ = vault.downloadState(of: id)
        _ = try vault.body(of: id)
    })
}
summary("switch Note (downloadState + body)", switches)
// Switching away from an edited Note saves it first (AppStore.select → saveAll), on the same serial worker.
var edited: [Duration] = []
for (i, id) in picks.prefix(50).enumerated() {
    let body = try vault.body(of: id)
    let next = picks[(i + 1) % picks.count]
    edited.append(try clock.measure {
        try vault.save(body + "x", to: id)
        _ = vault.downloadState(of: next)
        _ = try vault.body(of: next)
    })
    try vault.save(body, to: id)
}
summary("switch from an edited Note (save + open)", edited)

// Search: as typed, one query per keystroke.
for query in ["的", "搜", "搜索", "全文搜索", "红烧肉的关键", "Swift", "trigram", "龘", "不存在的词语"] {
    _ = try vault.search(query)
    summary("search(\"\(query)\")", try (0..<10).map { _ in try clock.measure { _ = try vault.search(query) } })
}
print(String(format: "resident memory of this process: %.0f MB", residentMB()))
