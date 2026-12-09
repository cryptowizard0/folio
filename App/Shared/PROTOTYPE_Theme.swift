// PROTOTYPE — throwaway, lives only on the `prototype/themes` branch. Do not merge.
//
// Question: which visual theme should Folio adopt (layout unchanged)? Three variants:
//   native   — system semantic colours, icon indigo accent, grey Markdown markers
//   paper    — warm paper background, ink-blue accent, New York serif titles / preview
//   graphite — greyscale + one accent, apple.com text colours, near-invisible markers
//
// Pick with env vars on the dev build, or flip live with the floating pill (← → cycle theme, L/D appearance):
//   FOLIO_PROTO_THEME=native|paper|graphite  FOLIO_PROTO_APPEARANCE=light|dark  FOLIO_PROTO_OPEN=<note title>
import AppKit
import SwiftUI
import Observation

enum ProtoTheme: String, CaseIterable {
    case native, paper, graphite

    var name: String {
        switch self {
        case .native: "原生"
        case .paper: "纸张"
        case .graphite: "石墨"
        }
    }

    // MARK: Colours

    var accent: NSColor {
        switch self {
        case .native, .graphite: .proto(light: 0x4F6BED, dark: 0x6F8BFF)
        case .paper: .proto(light: 0x3B5BDB, dark: 0x7B93F5)
        }
    }

    var pin: NSColor {
        switch self {
        case .native, .paper: .proto(light: 0xF0883E, dark: 0xF59E5B)
        case .graphite: .proto(light: 0x86868B, dark: 0x86868B)
        }
    }

    /// nil = system `textBackgroundColor`.
    var editorBackground: NSColor? {
        switch self {
        case .native: nil
        case .paper: .proto(light: 0xFBFAF7, dark: 0x1C1B19)
        case .graphite: .proto(light: 0xFFFFFF, dark: 0x161618)
        }
    }

    var text: NSColor {
        switch self {
        case .native: .textColor
        case .paper: .proto(light: 0x2B2A27, dark: 0xE8E4DC)
        case .graphite: .proto(light: 0x1D1D1F, dark: 0xF5F5F7)
        }
    }

    var secondaryText: NSColor {
        switch self {
        case .native: .secondaryLabelColor
        case .paper: .proto(light: 0x7A746B, dark: 0x9C968C)
        case .graphite: .proto(light: 0x86868B, dark: 0x86868B)
        }
    }

    var marker: NSColor {
        switch self {
        case .native: .tertiaryLabelColor
        case .paper: .proto(light: 0xB5AFA4, dark: 0x5E5A53)
        case .graphite: .proto(light: 0xC7C7CC, dark: 0x48484A)
        }
    }

    var codeText: NSColor {
        switch self {
        case .native: .labelColor
        case .paper: .proto(light: 0x5B4636, dark: 0xD9C9B4)
        case .graphite: .proto(light: 0x3A3A3C, dark: 0xD1D1D6)
        }
    }

    var codeBackground: NSColor {
        switch self {
        case .native: .quaternarySystemFill
        case .paper: .proto(light: 0xF2EFE9, dark: 0x262421)
        case .graphite: .proto(light: 0xF5F5F7, dark: 0x232326)
        }
    }

    // MARK: Fonts

    func bodyFont(size: CGFloat) -> NSFont {
        .systemFont(ofSize: size)
    }

    func headingFont(size: CGFloat) -> NSFont {
        switch self {
        case .native: .systemFont(ofSize: size, weight: .bold)
        case .paper: .proto(serif: size, weight: .semibold)
        case .graphite: .systemFont(ofSize: size, weight: .semibold)
        }
    }

    var titleFont: Font {
        switch self {
        case .native: .system(size: 22, weight: .bold)
        case .paper: .system(size: 26, weight: .semibold, design: .serif)
        case .graphite: .system(size: 24, weight: .semibold)
        }
    }

    var titleTracking: CGFloat { self == .graphite ? -0.4 : 0 }

    var lineSpacing: CGFloat {
        switch self {
        case .native: 4
        case .paper: 7
        case .graphite: 5
        }
    }

    // MARK: Preview CSS (overrides preview.css and the highlight.js GitHub theme)

    var previewCSS: String {
        let common = """
        h1, h2 { border-bottom: 0 !important; padding-bottom: 0 !important; }
        blockquote { border-left-width: 3px !important; }
        pre code.hljs { color: var(--code-text); }
        """
        switch self {
        case .native:
            return common + """
            :root { --text: #1d1d1f; --muted: #6e6e73; --border: #e5e5ea; --code-bg: rgba(0,0,0,0.05);
                    --link: #4F6BED; --quote: #6e6e73; --code-text: #1d1d1f; }
            @media (prefers-color-scheme: dark) {
              :root { --text: #ececec; --muted: #98989d; --border: #3a3a3c; --code-bg: rgba(255,255,255,0.07);
                      --link: #6F8BFF; --quote: #98989d; --code-text: #ececec; } }
            body { line-height: 1.6; }
            blockquote { border-left-color: var(--link) !important; }
            """
        case .paper:
            return common + """
            :root { --text: #2B2A27; --muted: #7A746B; --border: #E6E1D8; --code-bg: #F2EFE9;
                    --link: #3B5BDB; --quote: #7A746B; --code-text: #5B4636; }
            @media (prefers-color-scheme: dark) {
              :root { --text: #E8E4DC; --muted: #9C968C; --border: #3A3733; --code-bg: #262421;
                      --link: #7B93F5; --quote: #9C968C; --code-text: #D9C9B4; } }
            html { background: #FBFAF7; }
            @media (prefers-color-scheme: dark) { html { background: #1C1B19; } }
            body { font-family: "New York", ui-serif, "Songti SC", serif; line-height: 1.75; font-size: 1.06rem; }
            h1, h2, h3 { font-family: ui-serif, "New York", "Songti SC", serif; font-weight: 600; }
            blockquote { font-style: italic; border-left-width: 2px !important; }
            code, pre { font-family: ui-monospace, "SF Mono", monospace; }
            """
        case .graphite:
            return common + """
            :root { --text: #1D1D1F; --muted: #86868B; --border: #E8E8ED; --code-bg: #F5F5F7;
                    --link: #4F6BED; --quote: #86868B; --code-text: #3A3A3C; }
            @media (prefers-color-scheme: dark) {
              :root { --text: #F5F5F7; --muted: #86868B; --border: #2C2C2E; --code-bg: #232326;
                      --link: #6F8BFF; --quote: #86868B; --code-text: #D1D1D6; } }
            html { background: #FFFFFF; }
            @media (prefers-color-scheme: dark) { html { background: #161618; } }
            h1, h2, h3 { letter-spacing: -0.01em; font-weight: 600; }
            /* monochrome code: keywords and strings only change weight / shade */
            .hljs [class^="hljs-"], .hljs [class*=" hljs-"] { color: inherit !important; }
            .hljs-keyword, .hljs-built_in, .hljs-type { font-weight: 600; }
            .hljs-string, .hljs-number { color: var(--link) !important; }
            .hljs-comment { color: var(--muted) !important; font-style: italic; }
            """
        }
    }
}

/// The live choice; read by views so the pill can switch it at runtime.
@MainActor @Observable
final class ProtoThemeStore {
    static let shared = ProtoThemeStore()

    var theme: ProtoTheme = ProcessInfo.processInfo.environment["FOLIO_PROTO_THEME"].flatMap(ProtoTheme.init) ?? .native
    var isDark: Bool = ProcessInfo.processInfo.environment["FOLIO_PROTO_APPEARANCE"] == "dark" {
        didSet { applyAppearance() }
    }

    func applyAppearance() {
        NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    func cycle(_ step: Int) {
        let all = ProtoTheme.allCases
        theme = all[(all.firstIndex(of: theme)! + step + all.count) % all.count]
    }
}

/// Floating pill for flipping variants: ← / → theme, L/D appearance. Obviously not part of the design.
struct ProtoSwitcher: View {
    @State private var themes = ProtoThemeStore.shared
    var body: some View {
        if ProcessInfo.processInfo.environment["FOLIO_PROTO_HIDE_PILL"] == nil {
            HStack(spacing: 10) {
                Button("‹") { themes.cycle(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Text("PROTOTYPE · \(themes.theme.name)").monospaced()
                Button("›") { themes.cycle(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider().frame(height: 14)
                Button(themes.isDark ? "深色" : "浅色") { themes.isDark.toggle() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(Color(red: 1, green: 0.1, blue: 0.5)))
            .shadow(radius: 6, y: 2)
            .padding(.bottom, 14)
        }
    }
}

extension NSColor {
    static func proto(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

extension NSFont {
    static func proto(serif size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

import WebKit

/// PROTOTYPE: the app photographs its own window (no Screen Recording permission needed) to FOLIO_PROTO_SNAPSHOT,
/// pasting in the web views' own snapshots (cacheDisplay leaves them blank), then quits.
@MainActor
enum ProtoSnapshot {
    static func runIfRequested() async {
        guard let path = ProcessInfo.processInfo.environment["FOLIO_PROTO_SNAPSHOT"] else { return }
        try? await Task.sleep(for: .seconds(3))
        guard let window = NSApp.windows.first(where: { $0.isVisible }), let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        let image = NSImage(size: frameView.bounds.size)
        image.addRepresentation(rep)
        var pastes: [(NSImage, NSRect)] = []
        for web in webViews(in: frameView) where !web.isHiddenOrHasHiddenAncestor && web.bounds.width > 10 {
            if let snap = try? await web.takeSnapshot(configuration: nil) {
                pastes.append((snap, web.convert(web.bounds, to: frameView)))
            }
        }
        let out = NSImage(size: frameView.bounds.size)
        out.lockFocus()
        image.draw(in: frameView.bounds)
        for (snap, rect) in pastes {
            snap.draw(in: frameView.isFlipped ? NSRect(x: rect.minX, y: frameView.bounds.height - rect.maxY,
                                                       width: rect.width, height: rect.height) : rect)
        }
        out.unlockFocus()
        if let tiff = out.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(filePath: path))
        }
        NSApp.terminate(nil)
    }

    private static func webViews(in view: NSView) -> [WKWebView] {
        (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(webViews)
    }
}
