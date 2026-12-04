#!/usr/bin/env swift
// Generates a test Vault for performance checks (ticket #8): by default 10,000 Notes of Chinese and mixed
// Chinese/English Markdown, spread over 20 Notebooks (Inbox included), with Obsidian-style sub-folders, loose Notes
// directly under `Notebooks/`, some front matter, and modification times spread over three years.
// The output is deterministic for a given seed, so numbers measured on it are comparable between runs.
//
//   scripts/generate-vault.swift <empty-or-new-folder> [--notes 10000] [--seed 1]
//
// Writes plain files only (no index); open the folder in Folio, or let `Vault.reconcile()` index it.
// Every Note contains the phrase "全文搜索" at least once, and every 10th Note the word "Swift", so benchmarks
// have known matches; "龘" never appears.
import Foundation

struct SplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }
    mutating func pick<T>(_ items: [T]) -> T { items[int(0...items.count - 1)] }
    mutating func chance(_ percent: Int) -> Bool { int(0...99) < percent }
}

let notebooks = [
    "收件箱", "工作", "读书笔记", "项目 Folio", "旅行", "生活", "学习", "会议记录", "日记", "灵感",
    "健康", "财务", "Swift", "Design", "Archive", "菜谱", "电影", "摄影", "家庭", "研究",
]
let subfolders = ["2024", "2025", "草稿", "参考资料/论文", "attachments-notes"]
let titleWords = [
    "周报", "月报", "读后感", "会议纪要", "想法", "清单", "计划", "复盘", "总结", "随笔", "教程", "笔记",
    "架构设计", "性能优化", "旅行攻略", "菜谱", "书摘", "影评", "Swift 并发", "SwiftUI 布局", "SQLite", "iCloud 同步",
]
let sentences = [
    "今天把全文搜索的实现方式又梳理了一遍，决定继续使用 trigram 分词器。",
    "这本书的第三章讲的是如何在复杂系统里找到真正的瓶颈，而不是凭感觉优化。",
    "早上六点起床，沿着河边跑了五公里，天气很好，风有点大。",
    "会议上讨论了下个季度的目标，大家一致认为应该先把基础打牢。",
    "印象笔记的三栏布局很顺手，但数据锁在应用里，迁移起来很麻烦。",
    "Obsidian 用纯 Markdown 文件，数据是自己的，这一点非常重要。",
    "读书和记笔记分在两个应用里，书读到哪、笔记记在哪，彼此不相通。",
    "冷启动的时间主要花在索引加载和第一屏渲染上，需要分别测量。",
    "周末去了一趟杭州，西湖边的人比想象中少，龙井虾仁味道一般。",
    "这道红烧肉的关键是先煸出油脂，再加冰糖炒出糖色，最后小火慢炖一个小时。",
    "The quick brown fox jumps over the lazy dog, and then writes some notes about it.",
    "Swift 的 actor 模型让并发代码更安全，但跨 actor 调用都需要 await。",
    "SQLite 的 WAL 模式允许读写并发，适合桌面应用的本地索引。",
    "iCloud Drive 会在后台同步文件，应用只需要通过 NSFileCoordinator 读写即可。",
    "拍照的时候尽量利用早晚的侧光，画面层次会丰富很多。",
    "这部电影的节奏很慢，但最后二十分钟把前面所有的铺垫都串了起来。",
    "预算表需要每个月更新一次，固定支出和可变支出分开记录。",
    "孩子今天第一次自己骑自行车，摔了两次，最后还是骑到了公园门口。",
    "论文的实验部分设计得很巧妙，对照组和实验组只差一个变量。",
    "灵感往往出现在散步或者洗澡的时候，所以随手记录非常重要。",
    "性能优化之前一定要先测量，否则很容易优化了不重要的部分。",
    "把大任务拆成小步骤，每一步都能单独验证，进度就会稳定很多。",
    "中文分词一直是全文检索的难点，trigram 用空间换来了简单和稳定。",
    "下周要准备一次分享，主题是如何用纯文本管理个人知识。",
    "晚上读了半本《思考，快与慢》，系统一和系统二的比喻很有意思。",
    "数据库迁移只能追加新的版本，永远不要修改已经发布的迁移。",
    "设计评审时有人提出，书架的封面网格应该支持键盘导航。",
    "医生建议每天至少走八千步，少吃夜宵，保证七个小时睡眠。",
    "这个 bug 只在文件名包含冒号的时候出现，原因是路径被错误地拆分了。",
    "手冲咖啡的水温控制在九十二度左右，粉水比一比十五，口感最平衡。",
]
let listItems = [
    "整理收件箱里的笔记", "回复邮件", "买牛奶和鸡蛋", "复习 Swift 并发", "写周报", "预订酒店", "给植物浇水",
    "跑步五公里", "读完第五章", "更新预算表", "备份照片", "review pull request",
]
let codeSnippets = [
    "```swift\nlet vault = try Vault.open(at: url, indexURL: index)\nlet notes = try vault.notes(in: .allNotes)\n```",
    "```sql\nSELECT * FROM note WHERE notebook = ? ORDER BY modified DESC;\n```",
    "```sh\nswift test --filter Performance\n```",
]

func makeBody(_ rng: inout SplitMix64, index: Int) -> String {
    var blocks: [String] = []
    let paragraphs = rng.chance(10) ? rng.int(12...40) : rng.int(1...8) // a few long Notes
    for p in 0..<paragraphs {
        if p > 0, rng.chance(25) { blocks.append("## " + rng.pick(titleWords)) }
        if rng.chance(15) {
            blocks.append((0..<rng.int(2...6)).map { _ in (rng.chance(30) ? "- [ ] " : "- ") + rng.pick(listItems) }
                .joined(separator: "\n"))
        } else if rng.chance(5) {
            blocks.append(rng.pick(codeSnippets))
        } else {
            blocks.append((0..<rng.int(1...5)).map { _ in rng.pick(sentences) }.joined())
        }
    }
    // Known matches for benchmarks: every Note mentions 全文搜索; every 10th mentions Swift.
    blocks.insert("关于全文搜索的第 \(index) 条记录。" + (index % 10 == 0 ? "顺便学了点 Swift。" : ""), at: rng.int(0...blocks.count))
    return blocks.joined(separator: "\n\n") + "\n"
}

// MARK: - Main

var arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String, default value: Int) -> Int {
    guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count, let n = Int(arguments[i + 1]) else { return value }
    arguments.removeSubrange(i...i + 1)
    return n
}
let noteCount = option("--notes", default: 10_000)
let seed = option("--seed", default: 1)
guard arguments.count == 1 else {
    FileHandle.standardError.write(Data("usage: generate-vault.swift <folder> [--notes 10000] [--seed 1]\n".utf8))
    exit(64)
}
let root = URL(filePath: arguments[0], directoryHint: .isDirectory)
let fm = FileManager.default
if let existing = try? fm.contentsOfDirectory(atPath: root.path), !existing.filter({ !$0.hasPrefix(".") }).isEmpty {
    FileHandle.standardError.write(Data("\(root.path) is not empty; refusing to write into it\n".utf8))
    exit(1)
}
for directory in ["Notebooks", "Attachments", "Books", ".folio", ".Trash"] {
    try fm.createDirectory(at: root.appending(path: directory), withIntermediateDirectories: true)
}

var rng = SplitMix64(state: UInt64(seed))
let newest = Date(timeIntervalSince1970: 1_796_000_000) // 2026-11
let threeYears: Double = 3 * 365 * 24 * 3600
var bytes = 0
let start = Date()
for i in 1...noteCount {
    var directory = "Notebooks"
    if !rng.chance(1) { // ~1% loose Notes directly under Notebooks/ (they show only in All notes)
        directory += "/" + rng.pick(notebooks)
        if rng.chance(10) { directory += "/" + rng.pick(subfolders) } // Obsidian-style sub-folders
    }
    let title = rng.chance(85) ? "\(rng.pick(titleWords)) \(i)" : "Note \(i) about \(rng.pick(["search", "sync", "books", "ideas"]))"
    var text = makeBody(&rng, index: i)
    if rng.chance(5) { text = "---\ntags: [\(rng.pick(["工作", "读书", "swift"]))]\naliases: []\n---\n" + text }
    let url = root.appending(path: "\(directory)/\(title).md")
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = Data(text.utf8)
    try data.write(to: url)
    bytes += data.count
    let modified = newest.addingTimeInterval(-Double(rng.next() % UInt64(threeYears)))
    try fm.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
}
print("Generated \(noteCount) Notes (\(bytes / 1_000_000) MB of Markdown) in \(root.path) "
    + "in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
