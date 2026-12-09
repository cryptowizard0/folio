import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

/// Folio's colours beyond the system's semantic ones: the App icon's indigo as the accent (links, quote bars, controls)
/// and its bookmark-ribbon orange for Pinned. Everything else uses system colours, so light / dark just works.
/// The accent is also `AccentColor` in Assets.xcassets (the Xcode build); keep the two in step.
enum Theme {
    static let accent = Color(nsColor: .folioAccent)
    static let pinned = Color(nsColor: .folioPinned)
}

#if canImport(AppKit)
extension NSColor {
    static let folioAccent = NSColor(light: 0x4F6BED, dark: 0x6F8BFF)
    static let folioPinned = NSColor(light: 0xF0883E, dark: 0xF59E5B)

    /// A colour that resolves per appearance at draw time (sRGB hex values).
    convenience init(light: UInt32, dark: UInt32) {
        self.init(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}
#endif
