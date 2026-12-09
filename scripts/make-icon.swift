// Draws Folio's app icon and writes every size the macOS AppIcon set needs.
//
//   swift scripts/make-icon.swift
//
// Output: Resources/Assets.xcassets/AppIcon.appiconset/*.png (committed, so building needs no extra step).
// The icon is a blue notebook — spine, a page block peeking out on the right, a ribbon bookmark — on a
// light rounded-rect tile. Drawn on Apple's macOS icon grid: 1024 canvas, 824 body inset 100, corner 185.

import AppKit
import CoreGraphics

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

/// Vertical gradient, first color at the top.
func vertical(_ ctx: CGContext, _ colors: [CGColor], top: CGFloat, bottom: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// Closed polygon with corner `i` rounded by `radii[i]`.
func rounded(_ pts: [CGPoint], _ radii: [CGFloat]) -> CGPath {
    let p = CGMutablePath()
    let n = pts.count
    p.move(to: CGPoint(x: (pts[n - 1].x + pts[0].x) / 2, y: (pts[n - 1].y + pts[0].y) / 2))
    for i in 0..<n { p.addArc(tangent1End: pts[i], tangent2End: pts[(i + 1) % n], radius: radii[i]) }
    p.closeSubpath()
    return p
}

/// Rect with one radius for the left (spine) corners and another for the right ones.
func rect(_ r: CGRect, left: CGFloat, right: CGFloat) -> CGPath {
    rounded([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
             CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)], [left, right, right, left])
}

/// Fills `path` with a top-to-bottom gradient, optionally casting a soft shadow.
func fill(_ ctx: CGContext, _ path: CGPath, _ colors: [CGColor], shadow: (blur: CGFloat, color: CGColor)? = nil) {
    if let shadow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -shadow.blur / 2), blur: shadow.blur, color: shadow.color)
        ctx.addPath(path); ctx.setFillColor(colors.last!); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    vertical(ctx, colors, top: path.boundingBox.maxY, bottom: path.boundingBox.minY)
    ctx.restoreGState()
}

/// Draws the icon in a 1024×1024 coordinate space (origin bottom-left).
func drawIcon(_ ctx: CGContext) {
    // Tile.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.28))
    ctx.addPath(tile); ctx.setFillColor(rgb(0xE9ECF1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    vertical(ctx, [rgb(0xFFFFFF), rgb(0xE9ECF1)], top: 924, bottom: 100)
    ctx.restoreGState()
    ctx.addPath(tile); ctx.setStrokeColor(rgb(0x000000, 0.06)); ctx.setLineWidth(2); ctx.strokePath()

    let cover = CGRect(x: 292, y: 232, width: 432, height: 560)
    let coverShape = rect(cover, left: 30, right: 60)

    // Ribbon bookmark hanging below the cover (behind it).
    let rx = cover.minX + 300, rw: CGFloat = 50, tail = cover.minY - 82
    let ribbon = rounded([CGPoint(x: rx, y: cover.minY + 40), CGPoint(x: rx + rw, y: cover.minY + 40),
                          CGPoint(x: rx + rw, y: tail), CGPoint(x: rx + rw / 2, y: tail + 26), CGPoint(x: rx, y: tail)],
                         [0, 0, 6, 4, 6])
    fill(ctx, ribbon, [rgb(0xFFB43D), rgb(0xFF8A2A)], shadow: (10, rgb(0x000000, 0.15)))

    // Page block peeking out on the right; it carries the notebook's shadow.
    let pages = rect(cover.offsetBy(dx: 14, dy: 0).insetBy(dx: 0, dy: 16), left: 30, right: 52)
    fill(ctx, pages, [rgb(0xFFFFFF), rgb(0xEDE8DF)], shadow: (30, rgb(0x1B2A8F, 0.30)))
    ctx.addPath(pages); ctx.setStrokeColor(rgb(0x000000, 0.06)); ctx.setLineWidth(2); ctx.strokePath()

    // Cover, spine, hinge highlight, top sheen.
    fill(ctx, coverShape, [rgb(0x6A93FF), rgb(0x3D4FDB)])
    ctx.saveGState()
    ctx.addPath(coverShape); ctx.clip()
    let spine = CGRect(x: cover.minX, y: cover.minY, width: 74, height: cover.height)
    ctx.saveGState()
    ctx.clip(to: spine)
    vertical(ctx, [rgb(0x5378F0), rgb(0x2F3CB8)], top: cover.maxY, bottom: cover.minY)
    ctx.restoreGState()
    ctx.setFillColor(rgb(0xFFFFFF, 0.28))
    ctx.fill(CGRect(x: spine.maxX - 4, y: cover.minY, width: 4, height: cover.height))
    vertical(ctx, [rgb(0xFFFFFF, 0.18), rgb(0xFFFFFF, 0)], top: cover.maxY, bottom: cover.midY)
    ctx.restoreGState()
}

func png(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    drawIcon(ctx)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = root.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let file = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try png(pixels: points * scale).write(to: set.appendingPathComponent(file))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": file])
    }
}
let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.appendingPathComponent("Contents.json"))
try #"{ "info" : { "author" : "xcode", "version" : 1 } }"#.write(
    to: set.deletingLastPathComponent().appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("Wrote \(images.count) icons to \(set.path)")
