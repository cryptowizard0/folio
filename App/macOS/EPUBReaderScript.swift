import Foundation

/// Typography and theme for the EPUB reader, as the injected script takes them.
struct EPUBReaderStyle: Codable, Equatable {
    /// Root font size in percent; 100 leaves the book's own sizes alone.
    var fontScale: Int
    /// Line height for body text; `nil` keeps the book's.
    var lineHeight: Double?
    var theme: EPUBReaderTheme
}

/// The three reading themes. White keeps the book's own colours; sepia tints the page and default text; dark
/// forces light text on a dark page (the only way to make most books readable in the dark).
enum EPUBReaderTheme: String, Codable, CaseIterable, Identifiable {
    case white
    case sepia
    case dark

    var id: Self { self }

    var label: String {
        switch self {
        case .white: "白色"
        case .sepia: "米黄"
        case .dark: "深色"
        }
    }

    /// Page background, CSS hex.
    var background: String {
        switch self {
        case .white: "#ffffff"
        case .sepia: "#f5ecd7"
        case .dark: "#1d1d1f"
        }
    }

    /// Default text colour; `nil` keeps the book's.
    var foreground: String? {
        switch self {
        case .white: nil
        case .sepia: "#4b3b27"
        case .dark: "#d9d9d6"
        }
    }
}

/// The script injected into every chapter of an EPUB (in its own content world, so the book's scripts can't touch
/// it). It lays the chapter out in CSS columns, one screen-wide column per page, and turns pages by scrolling the
/// root horizontally. The only CSS it adds is for the columns, the page margins and the user's chosen typography
/// and theme; everything else is the book's own style.
///
/// Swift → JS (`window.folio`): `goTo(page)`, `goToFragment(id)`, `applyStyle(style)`.
/// JS → Swift (`messageHandlers.folio`): `{ type: "layout", page, pageCount, reason }` where reason is `load`
/// (chapter shown), `relayout` (resize, images or fonts loaded, style changed) or `link` (in-chapter link).
/// The load target comes from the URL: `#fragment`, or the query `folio-at=<progression 0–1 | end>`.
enum EPUBReaderScript {
    static let messageHandler = "folio"

    static func source(style: EPUBReaderStyle) -> String {
        let json = (try? JSONEncoder().encode(Payload(style))).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return script.replacingOccurrences(of: "__FOLIO_STYLE__", with: json)
    }

    /// What the script receives: the style plus the theme's colours.
    private struct Payload: Encodable {
        let fontScale: Int
        let lineHeight: Double?
        let background: String
        let foreground: String?
        let forceColors: Bool

        init(_ style: EPUBReaderStyle) {
            fontScale = style.fontScale
            lineHeight = style.lineHeight
            background = style.theme.background
            foreground = style.theme.foreground
            forceColors = style.theme == .dark
        }
    }

    static func styleArgument(_ style: EPUBReaderStyle) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(Payload(style)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    private static let script = #"""
(() => {
  if (window.folio) return;
  const XHTML = 'http://www.w3.org/1999/xhtml';
  let style = __FOLIO_STYLE__;
  let page = 0, pageCount = 1;

  const sheet = document.createElementNS(XHTML, 'style');
  sheet.id = 'folio-reader';
  (document.head || document.documentElement).appendChild(sheet);
  const sentinel = document.createElementNS(XHTML, 'span');
  sentinel.id = 'folio-reader-end';

  const width = () => window.innerWidth;
  const marginX = () => Math.round(Math.min(72, Math.max(28, width() * 0.06)));
  const marginY = () => Math.round(Math.min(56, Math.max(28, window.innerHeight * 0.05)));

  function css() {
    const mx = marginX(), my = marginY();
    let rules = `
      html { height: 100vh !important; width: 100vw !important; max-width: none !important;
             margin: 0 !important; padding: 0 !important; overflow: hidden !important;
             background: ${style.background} !important; }
      body { box-sizing: border-box !important; height: calc(100vh - ${2 * my}px) !important;
             width: auto !important; max-width: none !important; min-height: 0 !important;
             margin: ${my}px ${mx}px !important; padding: 0 !important; overflow: visible !important;
             column-width: calc(100vw - ${2 * mx}px) !important; column-gap: ${2 * mx}px !important;
             column-fill: auto !important; -webkit-column-break-inside: auto; }
      img, svg, video, image { max-width: 100% !important; max-height: calc(100vh - ${2 * my}px) !important;
             object-fit: contain; break-inside: avoid; }
      #folio-reader-end { display: inline !important; }
    `;
    if (style.fontScale !== 100) rules += `html { font-size: ${style.fontScale}% !important; }`;
    if (style.lineHeight) {
      rules += `body, body p, body li, body div, body blockquote, body dd, body dt, body td, body span
                { line-height: ${style.lineHeight} !important; }`;
    }
    if (style.foreground) {
      rules += style.forceColors
        ? `body, body * { color: ${style.foreground} !important; background-color: transparent !important;
                          border-color: #555 !important; }
           body a, body a * { color: #8ab4f8 !important; }`
        : `html, body { color: ${style.foreground}; }`;
    }
    return rules;
  }

  // Pages are turned by shifting the body left by whole screens (scrolling can't reach the last page: the
  // overflowing columns don't carry the body's right margin). `offset` is the shift now applied.
  let offset = 0;
  const left = (el) => el.getBoundingClientRect().left + offset;

  function measure() {
    if (document.body && sentinel.parentNode !== document.body) document.body.appendChild(sentinel);
    pageCount = Math.max(1, Math.floor(Math.max(0, left(sentinel) - 1) / width()) + 1);
  }

  function show(p) {
    page = Math.max(0, Math.min(pageCount - 1, p));
    offset = page * width();
    if (document.body) document.body.style.setProperty('transform', `translateX(${-offset}px)`, 'important');
    window.scrollTo(0, 0);
  }

  function post(reason) {
    window.webkit.messageHandlers.folio.postMessage({ type: 'layout', page, pageCount, reason });
  }

  function fragmentPage(id) {
    const el = document.getElementById(id) || document.getElementsByName(id)[0];
    if (!el) return null;
    return Math.floor(Math.max(0, left(el)) / width());
  }

  function layout(reason, target) {
    const progression = pageCount > 0 ? page / pageCount : 0;
    sheet.textContent = css();
    measure();
    let p = Math.round(progression * pageCount);
    if (target) {
      if (target.fragment != null) p = fragmentPage(target.fragment) ?? 0;
      else if (target.end) p = pageCount - 1;
      else p = Math.floor((target.progression || 0) * pageCount + 1e-6);
    }
    show(p);
    post(reason);
  }

  function initialTarget() {
    if (location.hash.length > 1) return { fragment: decodeURIComponent(location.hash.slice(1)) };
    const at = new URLSearchParams(location.search).get('folio-at');
    if (at === 'end') return { end: true };
    return { progression: Math.min(1, Math.max(0, parseFloat(at) || 0)) };
  }

  let started = false;
  let relayoutTimer = null;
  function scheduleRelayout() {
    if (!started) return;
    clearTimeout(relayoutTimer);
    relayoutTimer = setTimeout(() => layout('relayout'), 120);
  }

  window.folio = {
    goTo(p) { if (started) show(p); return page; },
    goToFragment(id) { const p = fragmentPage(id); if (p != null) show(p); return page; },
    applyStyle(s) { style = s; layout('relayout'); },
  };

  // Lay out once the book's stylesheets and images are in: until then WebKit doesn't apply our sheet either.
  function start() {
    if (started) return;
    started = true;
    layout('load', initialTarget());
    if (document.fonts) document.fonts.ready.then(scheduleRelayout);
  }
  if (document.readyState === 'complete') start(); else window.addEventListener('load', start);
  window.addEventListener('resize', scheduleRelayout);

  // Links within this chapter: page to the target instead of letting WebKit scroll there.
  document.addEventListener('click', (event) => {
    const link = event.target.closest ? event.target.closest('a[href]') : null;
    if (!link) return;
    const url = new URL(link.getAttribute('href'), location.href);
    if (url.protocol === location.protocol && url.host === location.host && url.pathname === location.pathname) {
      event.preventDefault();
      if (url.hash.length > 1) {
        const p = fragmentPage(decodeURIComponent(url.hash.slice(1)));
        if (p != null) { show(p); post('link'); }
      }
    }
  }, true);
})();
"""#
}
