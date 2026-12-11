// The AI sidebar page's API (ai.html), called from Swift (AIReplyView) with callAsyncJavaScript.
// Replies arrive as HTML rendered from the model's Markdown (FolioEditor's MarkdownRenderer). They are parsed in an
// inert <template>, so nothing in them loads before it is cleaned up: images become links (or their alt text) and
// anything else that could fetch is dropped. The page's CSP blocks whatever might slip through.
"use strict";

window.folioAI = (() => {
  const conversation = () => document.getElementById("conversation");

  // Highlighted HTML of code blocks seen before (keyed by language + source): replies are re-rendered while they
  // stream, and only new or changed blocks need highlighting again.
  const highlighted = new Map();
  const maxCached = 200;

  function highlightCode(root) {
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
  }

  function highlightSource(source, language) {
    try {
      if (language && window.hljs && window.hljs.getLanguage(language)) {
        return window.hljs.highlight(source, { language, ignoreIllegals: true }).value;
      }
    } catch (_) { /* fall through */ }
    return source.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  const dropped = "script, iframe, frame, frameset, object, embed, applet, video, audio, source, track, picture, " +
    "link, meta, base, style, form, svg, math, canvas, portal";

  // The reply's HTML as a fragment that can't reach the network.
  function cleanReply(html) {
    const template = document.createElement("template");
    template.innerHTML = html;
    const content = template.content;
    for (const element of content.querySelectorAll(dropped)) element.remove();
    for (const image of content.querySelectorAll("img")) {
      const source = image.getAttribute("src") || "";
      const alt = image.getAttribute("alt") || "";
      let replacement;
      if (/^https?:/i.test(source)) {
        replacement = document.createElement("a");
        replacement.href = source;
        replacement.textContent = "🖼 " + (alt || source);
      } else {
        replacement = document.createElement("span");
        replacement.textContent = alt ? "🖼 " + alt : "";
      }
      replacement.className = "image";
      image.replaceWith(replacement);
    }
    for (const element of content.querySelectorAll("[srcset], [ping], [background], [poster]")) {
      for (const name of ["srcset", "ping", "background", "poster"]) element.removeAttribute(name);
    }
    for (const input of content.querySelectorAll("input:not([type=checkbox])")) input.remove();
    highlightCode(content);
    return content;
  }

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function messageNode(item) {
    const node = element("div", "message");
    if (item.role === "user") {
      const question = element("div", "question", item.text);
      if (item.selection) question.appendChild(element("span", "selection", item.selection));
      node.appendChild(question);
      return node;
    }
    const reply = element("div", "reply markdown-body" + (item.streaming ? " typing" : ""));
    reply.appendChild(cleanReply(item.html));
    node.appendChild(reply);
    if (item.status || item.copyable) {
      const footer = element("div", "footer");
      footer.appendChild(element("span", "status" + (item.isError ? " error" : ""), item.status || ""));
      if (item.copyable) {
        const copy = element("button", "copy", "复制");
        copy.dataset.id = String(item.id);
        footer.appendChild(copy);
      }
      node.appendChild(footer);
    }
    return node;
  }

  document.addEventListener("click", (event) => {
    const button = event.target.closest && event.target.closest("button.copy");
    if (!button) return;
    window.webkit.messageHandlers.folioAI.postMessage({ copy: Number(button.dataset.id) });
    button.textContent = "已复制";
    setTimeout(() => { button.textContent = "复制"; }, 1500);
  });

  return {
    // Replaces the conversation. Keeps following the end while the user hasn't scrolled up.
    render(items) {
      const root = document.documentElement;
      const atEnd = root.scrollHeight - root.scrollTop - window.innerHeight < 40;
      const fragment = document.createDocumentFragment();
      for (const item of items) fragment.appendChild(messageNode(item));
      conversation().replaceChildren(fragment);
      if (atEnd) window.scrollTo(0, root.scrollHeight);
    },
  };
})();
