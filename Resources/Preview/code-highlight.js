// A small, language-agnostic code highlighter for the preview: comments, strings, numbers and common keywords,
// emitted with highlight.js class names (hljs-comment, hljs-string, …) so preview.css styles either one.
// preview.js prefers highlight.js (window.hljs) when highlight.min.js is bundled and knows the language.
"use strict";

window.folioHighlight = (() => {
  const keywords = new Set((
    "abstract as async await break case catch class const continue def default defer del do elif else enum " +
    "export extends extension false final finally fn for func function go guard if impl import in init " +
    "interface internal is let loop match mod module mut new nil none not null object of or and override " +
    "package pass private protected protocol pub public raise return self Self static struct super switch " +
    "this throw throws trait true try type typeof undefined unless until use var void where while with yield " +
    "select from join on group by order having insert into values update set delete create table drop alter " +
    "begin end then local require lambda echo fi esac done"
  ).split(" "));

  const hashComments = new Set(["python", "py", "ruby", "rb", "sh", "bash", "zsh", "shell", "console", "yaml",
    "yml", "toml", "perl", "r", "makefile", "dockerfile", "ini", "conf", "elixir", "nim", "powershell", "ps1"]);
  const dashComments = new Set(["sql", "lua", "haskell", "hs", "elm", "ada"]);
  const noHighlight = new Set(["text", "txt", "plain", "plaintext", "markdown", "md"]);

  function escapeHTML(text) {
    return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function lexer(language) {
    const lang = language.toLowerCase();
    const lineComment = hashComments.has(lang) ? "#.*" : dashComments.has(lang) ? "--.*" : "//.*";
    return new RegExp([
      "(" + lineComment + "|/\\*[\\s\\S]*?\\*/|<!--[\\s\\S]*?-->)",                  // 1 comment
      "(\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*'|`(?:[^`\\\\]|\\\\.)*`)", // 2 string
      "(\\b(?:0x[\\da-fA-F_]+|\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)\\b)",        // 3 number
      "([A-Za-z_$][\\w$]*)",                                                         // 4 word
    ].join("|"), "g");
  }

  return function highlight(source, language) {
    if (noHighlight.has(language.toLowerCase())) return escapeHTML(source);
    const pattern = lexer(language);
    let out = "", last = 0, match;
    while ((match = pattern.exec(source)) !== null) {
      const [token, comment, string, number, word] = match;
      let cls = null;
      if (comment) cls = "hljs-comment";
      else if (string) cls = "hljs-string";
      else if (number) cls = "hljs-number";
      else if (word && keywords.has(word)) cls = "hljs-keyword";
      else if (word && /^[A-Z][A-Za-z0-9]*[a-z]/.test(word)) cls = "hljs-type";
      if (!cls) continue;
      out += escapeHTML(source.slice(last, match.index)) + `<span class="${cls}">` + escapeHTML(token) + "</span>";
      last = match.index + token.length;
    }
    return out + escapeHTML(source.slice(last));
  };
})();
