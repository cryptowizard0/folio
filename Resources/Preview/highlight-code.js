// Code-block highlighting shared by the preview (preview.html) and the AI sidebar (ai.html). Load it after
// highlight.min.js and before the page's own script.
"use strict";

// Returns a function that highlights every `pre > code` under a root element with highlight.js, by the fence's
// language; plain text without one or for an unknown language. The highlighted HTML of code blocks seen before is
// kept (keyed by language + source, at most `maxCached` of them), so re-rendering while the user types or a reply
// streams only highlights the blocks that are new or changed.
window.folioCodeHighlighter = (maxCached) => {
  const highlighted = new Map();

  function highlightSource(source, language) {
    try {
      if (language && window.hljs && window.hljs.getLanguage(language)) {
        return window.hljs.highlight(source, { language, ignoreIllegals: true }).value;
      }
    } catch (_) { /* fall through */ }
    return source.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  return (root) => {
    for (const code of root.querySelectorAll("pre > code")) {
      const language = (/(?:^|\s)language-([\w+#.-]+)/.exec(code.className) || [])[1] || "";
      const key = language + "\n" + code.textContent;
      let html = highlighted.get(key);
      if (html === undefined) {
        html = highlightSource(code.textContent, language);
        if (highlighted.size >= maxCached) highlighted.clear();
        highlighted.set(key, html);
      }
      code.innerHTML = html;
      code.classList.add("hljs");
    }
  };
};
