import Foundation
import Testing
import FolioEditor

@Suite("Markdown 渲染")
struct MarkdownRendererTests {
    @Test("GFM 表格渲染成 <table>，带表头和单元格")
    func tablesRenderAsHTMLTables() {
        let html = render("""
        | 书名 | 作者 |
        | --- | --- |
        | 人类简史 | 赫拉利 |
        """)

        #expect(html.contains("<table>"))
        #expect(html.contains("<th>书名</th>"))
        #expect(html.contains("<td>人类简史</td>"))
    }

    @Test("任务列表渲染成复选框，已完成的项打勾")
    func taskListsRenderAsCheckboxes() {
        let html = render("""
        - [ ] 买书
        - [x] 读完
        """)

        #expect(html.contains(#"<input type="checkbox" disabled="" /> 买书"#))
        #expect(html.contains(#"<input type="checkbox" checked="" disabled="" /> 读完"#))
    }

    @Test("~~删除线~~ 渲染成 <del>")
    func strikethroughRendersAsDel() {
        #expect(render("~~过时~~").contains("<del>过时</del>"))
    }

    @Test("围栏代码保留语言名，供预览高亮；代码里的 Markdown 和 HTML 不被解释")
    func fencedCodeKeepsItsLanguage() {
        let html = render("""
        ```swift
        let a = **b** < c
        ```
        """)

        #expect(html.contains(#"<pre><code class="language-swift">let a = **b** &lt; c"#))
    }

    @Test("Obsidian 的 [[双链]] 和 ![[嵌入]] 按原文显示")
    func obsidianLinksAndEmbedsStayLiteral() {
        let html = render("见 [[读书笔记]] 和 ![[封面.png]]")

        #expect(html.contains("<p>见 [[读书笔记]] 和 ![[封面.png]]</p>"))
        #expect(!html.contains("<a"))
        #expect(!html.contains("<img"))
    }

    @Test("Obsidian 的 callout 按原文显示为普通引用")
    func obsidianCalloutsStayLiteral() {
        let html = render("""
        > [!note] 提示
        > 内容
        """)

        #expect(html.contains("<blockquote>"))
        #expect(html.contains("[!note] 提示"))
    }

    @Test("<script> 等危险标签被转义，普通内联 HTML 保留")
    func dangerousTagsAreEscaped() {
        let html = render("<b>粗</b> <script>alert(1)</script>")

        #expect(html.contains("<b>粗</b>"))
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;script>"))
    }

    @Test("标题带源码行号，分栏模式据此对齐滚动")
    func headingsCarryTheirSourceLine() {
        let html = MarkdownRenderer.html("""
        第一段

        ## 第二节
        """)

        #expect(html.contains(#"<h2 data-sourcepos="3:1-3:"#))
    }
}

/// Renders and drops the `data-sourcepos` attributes, so content assertions read like plain HTML.
private func render(_ markdown: String) -> String {
    MarkdownRenderer.html(markdown)
        .replacingOccurrences(of: #" data-sourcepos="[^"]*""#, with: "", options: .regularExpression)
}
