import Foundation
import Testing
import FolioCore

@Suite("搜索")
struct SearchTests {
    @Test("中文全文搜索：正文命中的 Note 带命中片段，命中的词被标出")
    func chineseFullTextSearchShowsTheMatchInASnippet() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/设计.md", "开头的一些铺垫文字。今天我们讨论了全文搜索的实现方式，决定用 trigram。\n后面还有很多别的内容。")
        try t.write("Notebooks/工作/无关.md", "这篇讲的是全文检索以外的事情")
        try t.vault.reconcile()

        let results = try t.vault.search("全文搜索")

        #expect(results.notes.map(\.note.title) == ["设计"])
        let snippet = try #require(results.notes.first?.snippet)
        #expect(snippet.highlights.map { String(snippet.text[$0]) } == ["全文搜索"])
        #expect(snippet.text.contains("讨论了全文搜索的实现"))
        #expect(!snippet.text.contains("\n"))
    }

    @Test("1 个或 2 个字的查询也能搜到，并显示命中片段")
    func oneAndTwoCharacterQueriesFallBackToSubstringMatching() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/中文.md", "这里讨论中文分词和搜索。", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.write("Notebooks/工作/英文.md", "English only", modified: TestClock.date("2026-12-02 09:00:00"))
        try t.vault.reconcile()

        let one = try t.vault.search("搜")
        let two = try t.vault.search("中文")

        #expect(one.notes.map(\.note.title) == ["中文"])
        #expect(one.notes.first?.snippet.highlightedTexts == ["搜"])
        #expect(two.notes.map(\.note.title) == ["中文"])
        #expect(two.notes.first?.snippet.text == "这里讨论中文分词和搜索。")
        #expect(two.notes.first?.snippet.highlightedTexts == ["中文"])
    }

    @Test("短查询里的 % 和 _ 按字面匹配，不当作通配符")
    func wildcardCharactersInShortQueriesAreLiteral() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/折扣.md", "打 8% 折")
        try t.write("Notebooks/工作/普通.md", "没有特殊字符")
        try t.vault.reconcile()

        #expect(try t.vault.search("%").notes.map(\.note.title) == ["折扣"])
        #expect(try t.vault.search("_").notes.isEmpty)
    }

    @Test("长查询里的引号、星号、连字符等按字面匹配，不会让搜索出错")
    func punctuationInLongQueriesIsLiteral() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/引用.md", "他说\"你好\"，然后用了 a-b* OR c 的写法")
        try t.write("Notebooks/工作/普通.md", "a b c 你好")
        try t.vault.reconcile()

        #expect(try t.vault.search("说\"你好\"").notes.map(\.note.title) == ["引用"])
        #expect(try t.vault.search("a-b* OR").notes.map(\.note.title) == ["引用"])
    }

    @Test("只有 Title 命中的 Note 也会搜到；英文不区分大小写；标题命中排在正文命中前面")
    func titlesAreSearchedAndLatinIsCaseInsensitive() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/Swift 并发笔记.md", "actor 与 Sendable", modified: TestClock.date("2026-11-01 09:00:00"))
        try t.write("Notebooks/工作/杂记.md", "顺便学了点 swift", modified: TestClock.date("2026-12-01 09:00:00"))
        try t.vault.reconcile()

        #expect(try t.vault.search("SWIFT").notes.map(\.note.title) == ["Swift 并发笔记", "杂记"])
        #expect(try t.vault.search("并发").notes.map(\.note.title) == ["Swift 并发笔记"])
        #expect(try t.vault.search("并发笔记").notes.map(\.note.title) == ["Swift 并发笔记"])
    }

    @Test("空查询不返回结果；搜索结果跟随移动和删除")
    func searchFollowsTheVault() throws {
        let t = try TestVault()
        try t.write("Notebooks/工作/周报.md", "本周完成了搜索功能")
        try t.write("Notebooks/工作/月报.md", "本月完成了搜索功能")
        try t.mkdir("Notebooks/归档")
        try t.vault.reconcile()

        #expect(try t.vault.search("  ").isEmpty)

        let moved = try t.vault.move(NoteID(path: "Notebooks/工作/周报.md"), to: "归档")
        try t.vault.delete(NoteID(path: "Notebooks/工作/月报.md"))

        #expect(try t.vault.search("搜索功能").notes.map(\.id) == [moved.id])
        #expect(try t.vault.search("搜索功能").notes.first?.note.notebook == "归档")
    }
}

extension SearchSnippet {
    /// The highlighted parts of the snippet text.
    var highlightedTexts: [String] { highlights.map { String(text[$0]) } }
}
