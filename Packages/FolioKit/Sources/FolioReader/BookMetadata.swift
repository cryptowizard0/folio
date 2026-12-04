import CoreGraphics
import Foundation
import ImageIO

/// What the Bookshelf shows about a Book file, read once at import (or when a Book first appears in the Vault).
public struct BookMetadata: Hashable, Sendable {
    /// `nil` if the file doesn't say; the Bookshelf then uses the file name.
    public var title: String?
    public var author: String?
    /// The cover image, encoded (PNG, JPEG, …): an EPUB's cover image as stored, a PDF's first page rendered as PNG.
    public var cover: Data?
    /// File extension for `cover` (`png`, `jpg`, …).
    public var coverExtension: String?

    public init(title: String? = nil, author: String? = nil, cover: Data? = nil, coverExtension: String? = nil) {
        self.title = title
        self.author = author
        self.cover = cover
        self.coverExtension = coverExtension
    }

    /// Reads title, author and cover from the file. Never throws: an unreadable file yields empty metadata.
    public static func read(from url: URL, format: BookFormat) -> BookMetadata {
        switch format {
        case .pdf: PDFMetadataReader.read(from: url)
        case .epub: (try? EPUBMetadataReader.read(from: url)) ?? BookMetadata()
        }
    }
}

/// PDF document info (Title, Author) and a first-page thumbnail, via CoreGraphics (no PDFKit/AppKit needed).
enum PDFMetadataReader {
    /// Thumbnail width in pixels.
    static let thumbnailWidth: CGFloat = 360

    static func read(from url: URL) -> BookMetadata {
        guard let document = CGPDFDocument(url as CFURL) else { return BookMetadata() }
        var metadata = BookMetadata()
        if let info = document.info {
            metadata.title = string(info, "Title")
            metadata.author = string(info, "Author")
        }
        if let page = document.page(at: 1), let png = thumbnail(of: page) {
            metadata.cover = png
            metadata.coverExtension = "png"
        }
        return metadata
    }

    private static func string(_ dictionary: CGPDFDictionaryRef, _ key: String) -> String? {
        var value: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dictionary, key, &value), let value,
              let text = CGPDFStringCopyTextString(value) as String? else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func thumbnail(of page: CGPDFPage) -> Data? {
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let quarterTurns = (Int(page.rotationAngle) / 90) % 2 != 0
        let aspect = quarterTurns ? box.width / box.height : box.height / box.width
        let size = CGSize(width: thumbnailWidth, height: (thumbnailWidth * aspect).rounded())
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let target = CGRect(origin: .zero, size: size)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(target)
        // Scales up as well as down: the transform alone only shrinks.
        let scale = quarterTurns ? size.width / box.height : size.width / box.width
        context.scaleBy(x: scale, y: scale)
        let unscaled = CGRect(x: 0, y: 0, width: size.width / scale, height: size.height / scale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: unscaled, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
