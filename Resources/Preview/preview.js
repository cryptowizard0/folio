// The preview page's API, called from Swift (PreviewController) with callAsyncJavaScript.
// The page is loaded once and never reloaded: switching Notes only replaces #content.
"use strict";

window.folio = (() => {
  const content = () => document.getElementById("content");
  const base = () => document.getElementById("note-base");

  // highlight-code.js: the preview is re-rendered while the user types.
  const highlightCode = window.folioCodeHighlighter(500);

  // The first source line of an element rendered with cmark's data-sourcepos ("3:1-5:10" → 3).
  function sourceLine(element) {
    return parseInt(element.getAttribute("data-sourcepos"), 10);
  }

  let lastScroll = null;

  return {
    // Replaces the page content. `baseHref` is the Note's folder, so relative image links resolve against it.
    render(html, baseHref) {
      base().href = baseHref;
      const article = content();
      article.innerHTML = html;
      highlightCode(article);
      if (lastScroll) this.scrollToLine(lastScroll.line, lastScroll.lineCount);
    },

    setFontSize(px) {
      document.documentElement.style.setProperty("--font-size", px + "px");
    },

    // Split mode: shows the part of the preview that matches the editor's top visible line, by interpolating
    // between the headings above and below it (heading anchors), the top of the page and its end.
    scrollToLine(line, lineCount) {
      lastScroll = { line, lineCount };
      const maxY = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
      const anchors = [{ line: 1, y: 0 }];
      for (const heading of content().querySelectorAll("h1[data-sourcepos], h2[data-sourcepos], h3[data-sourcepos], h4[data-sourcepos], h5[data-sourcepos], h6[data-sourcepos]")) {
        const headingLine = sourceLine(heading);
        if (headingLine > anchors[anchors.length - 1].line) {
          anchors.push({ line: headingLine, y: Math.min(maxY, heading.getBoundingClientRect().top + window.scrollY - 8) });
        }
      }
      anchors.push({ line: Math.max(lineCount, anchors[anchors.length - 1].line + 1), y: maxY });

      let i = 0;
      while (i < anchors.length - 2 && anchors[i + 1].line <= line) i++;
      const from = anchors[i], to = anchors[i + 1];
      const fraction = Math.min(1, Math.max(0, (line - from.line) / (to.line - from.line)));
      window.scrollTo(0, from.y + (to.y - from.y) * fraction);
    },

    // Edit or Preview mode: no syncing.
    stopScrollSync() {
      lastScroll = null;
    },
  };
})();
