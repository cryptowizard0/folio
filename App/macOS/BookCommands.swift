import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// File › 导入书… (⌘⇧I): pick EPUB / PDF files to copy into the Vault's Bookshelf.
struct BookCommands: Commands {
    let store: AppStore

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("导入书…") { store.chooseBooksToImport() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(store.phase != .ready)
        }
    }
}

extension AppStore {
    /// Shows an open panel for EPUB and PDF files and imports the chosen ones.
    func chooseBooksToImport() {
        let panel = NSOpenPanel()
        panel.title = "导入书"
        panel.prompt = "导入"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.pdf, .epub]
        guard panel.runModal() == .OK else { return }
        importBooks(panel.urls)
    }
}

extension Image {
    /// A cached cover image file; `nil` if it can't be read.
    /// Decoded once and kept in memory (a Book's cover never changes: its file name is the bookId).
    init?(coverAt url: URL) {
        if let cached = coverCache.object(forKey: url as NSURL) {
            self.init(nsImage: cached)
            return
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        coverCache.setObject(image, forKey: url as NSURL)
        self.init(nsImage: image)
    }
}

/// NSCache is thread-safe.
nonisolated(unsafe) private let coverCache: NSCache<NSURL, NSImage> = {
    let cache = NSCache<NSURL, NSImage>()
    cache.countLimit = 300
    return cache
}()
