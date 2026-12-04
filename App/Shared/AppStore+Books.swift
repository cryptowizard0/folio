import Foundation
import Observation
import FolioCore
import FolioReader

/// The Bookshelf's UI state (ticket #6). Owned by `AppStore` as `shelf`; changed only by AppStore+Books.swift.
@MainActor @Observable
final class BookshelfState {
    /// Every Book, by title.
    var books: [Book] = []
    /// Opened and not Finished, most recently read first.
    var currentlyReading: [Book] = []

    /// The Book shown in the reader (the reading area replaces the cover grid).
    var openBook: Book?
    /// Its file, and where to start: its Reading position when it was opened (`nil`: from the beginning).
    var openBookURL: URL?
    var initialPosition: ReadingPosition?
    /// iCloud is still downloading the open Book; the reader shows "下载中" until it lands.
    var openBookIsDownloading = false
    /// Changes whenever a Book is (re)opened, so the reader view is rebuilt from scratch.
    var readerToken = UUID()

    /// A Reading position the reader reported that isn't saved yet (saved 2 s after the last page turn).
    var pendingPosition: (id: BookID, position: ReadingPosition)?
    var positionSaveTask: Task<Void, Never>?

    /// "已在书架" after importing Books that were already there.
    var notice: String?
}

/// Ticket #6: importing Books, the Bookshelf, Currently reading, Finished, and the Reading position.
/// Every Vault call goes through `worker`.
extension AppStore {
    static let readingPositionSaveDelay: Duration = .seconds(2)

    func reloadBooks() async {
        guard let worker else { return }
        do {
            let (books, reading) = try await worker.run { (try $0.books(), try $0.currentlyReading()) }
            shelf.books = books
            shelf.currentlyReading = reading
            if let open = shelf.openBook {
                if let current = books.first(where: { $0.id == open.id }) {
                    shelf.openBook = current // renamed, Finished changed, …
                    if shelf.openBookIsDownloading { await prepareReader(for: current) }
                } else {
                    closeBook() // deleted, here or elsewhere
                }
            }
        } catch {
            errorMessage = "无法读取书架：\(error.localizedDescription)"
        }
    }

    // MARK: - Importing

    /// Imports EPUB / PDF files (menu, toolbar, or dropped on the Bookshelf). Copies go into the Vault's `Books/`;
    /// Books already there are reported as "已在书架".
    func importBooks(_ urls: [URL]) {
        guard let worker, !urls.isEmpty else { return }
        if !sidebarSelection.showsBooks { sidebarSelection = .bookshelf }
        Task {
            var alreadyThere: [String] = []
            var unsupported: [String] = []
            for url in urls {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                do {
                    if case .alreadyOnShelf(let book) = try await worker.run({ try $0.importBook(from: url) }) {
                        alreadyThere.append(book.title)
                    }
                } catch BookError.unsupportedFormat {
                    unsupported.append(url.lastPathComponent)
                } catch {
                    errorMessage = "无法导入「\(url.lastPathComponent)」：\(error.localizedDescription)"
                }
            }
            await reloadBooks()
            var lines: [String] = []
            if !alreadyThere.isEmpty { lines.append(alreadyThere.map { "「\($0)」" }.joined(separator: "、") + "已在书架") }
            if !unsupported.isEmpty { lines.append("只能导入 EPUB 和 PDF：" + unsupported.joined(separator: "、")) }
            if !lines.isEmpty { shelf.notice = lines.joined(separator: "\n") }
        }
    }

    // MARK: - Reading

    /// Opens a Book in the reader at its Reading position, and records it as read now (joins Currently reading).
    func open(_ book: Book) {
        flushReadingPosition()
        shelf.openBook = book
        shelf.openBookURL = nil
        shelf.initialPosition = nil
        shelf.openBookIsDownloading = false
        shelf.readerToken = UUID()
        Task { await prepareReader(for: book) }
    }

    /// Opens a search result on the Bookshelf.
    func open(_ hit: BookSearchHit) {
        isSearchPresented = false
        saveAll()
        sidebarSelection = .bookshelf
        open(hit.book)
    }

    func closeBook() {
        flushReadingPosition()
        shelf.openBook = nil
        shelf.openBookURL = nil
        shelf.initialPosition = nil
        shelf.openBookIsDownloading = false
    }

    /// The reader reports every page turn here; the position is written to the Book's state file 2 s after the
    /// last one (and right away when the Book closes, the window loses focus or the app quits).
    func readingPositionDidChange(_ position: ReadingPosition) {
        guard let book = shelf.openBook else { return }
        shelf.pendingPosition = (book.id, position)
        shelf.positionSaveTask?.cancel()
        shelf.positionSaveTask = Task {
            try? await Task.sleep(for: Self.readingPositionSaveDelay)
            guard !Task.isCancelled else { return }
            flushReadingPosition()
        }
    }

    func flushReadingPosition() {
        shelf.positionSaveTask?.cancel()
        guard let pending = shelf.pendingPosition, let worker else { return }
        shelf.pendingPosition = nil
        worker.submit({ try $0.saveReadingPosition(pending.position, of: pending.id) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                Task { await self.reloadBooks() } // last read time → Currently reading order
            case .failure(let error):
                errorMessage = "无法保存阅读位置：\(error.localizedDescription)"
            }
        }
    }

    private func prepareReader(for book: Book) async {
        guard let worker else { return }
        do {
            let id = book.id
            let downloading = try await worker.run { try $0.downloadState(ofBook: id) } == .downloading
            guard shelf.openBook?.id == id else { return }
            shelf.openBookIsDownloading = downloading
            guard !downloading else { return }
            let (state, url) = try await worker.run { (try $0.openBook(id), try $0.fileURL(of: id)) }
            guard shelf.openBook?.id == id else { return }
            shelf.initialPosition = state.position
            shelf.openBookURL = url
            await reloadBooks()
        } catch {
            errorMessage = "无法打开「\(book.title)」：\(error.localizedDescription)"
            closeBook()
        }
    }

    // MARK: - Finished and deleting

    func setFinished(_ finished: Bool, for book: Book) {
        guard let worker else { return }
        worker.submit({ try $0.setFinished(finished, for: book.id) }) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { errorMessage = "无法标记读完：\(error.localizedDescription)" }
            Task { await self.reloadBooks() }
        }
    }

    /// Moves the Book to the Trash (restorable for 30 days, with its Reading position).
    func deleteBook(_ book: Book) {
        guard let worker else { return }
        if shelf.openBook?.id == book.id { closeBook() }
        worker.submit({ try $0.deleteBook(book.id) }) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { errorMessage = "无法删除书：\(error.localizedDescription)" }
            Task { await self.reloadLists() }
        }
    }
}

extension SidebarItem {
    /// The Bookshelf items: the window shows the Bookshelf / reader instead of the Note list and editor.
    var showsBooks: Bool {
        self == .bookshelf || self == .currentlyReading
    }
}
