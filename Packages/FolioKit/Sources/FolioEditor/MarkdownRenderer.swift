import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Markdown → HTML for the preview, using cmark-gfm with GitHub's extensions
/// (tables, task lists, strikethrough, autolinks, tag filter). A pure function: safe to call on any thread.
///
/// - Fenced code comes out as `<pre><code class="language-x">`, which the preview's highlighter picks up.
/// - Every block element carries `data-sourcepos="line:col-line:col"` (1-based lines), which split mode
///   uses to line the preview up with the editor.
/// - Raw HTML passes through, except tags GitHub filters (`<script>`, `<iframe>`, `<style>`…), which are escaped.
/// - Obsidian-only syntax (`[[link]]`, `![[embed]]`, `> [!note]` callouts) is not interpreted: it shows as written.
public enum MarkdownRenderer {
    private static let extensionsRegistered: Void = { cmark_gfm_core_extensions_ensure_registered() }()
    private static let extensionNames = ["table", "strikethrough", "tasklist", "autolink", "tagfilter"]

    public static func html(_ markdown: String) -> String {
        _ = extensionsRegistered
        let options = CMARK_OPT_UNSAFE | CMARK_OPT_SOURCEPOS
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in extensionNames {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }
        cmark_parser_feed(parser, markdown, markdown.utf8.count)
        guard let document = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(document) }
        guard let output = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser)) else { return "" }
        defer { free(output) }
        return String(cString: output)
    }
}
