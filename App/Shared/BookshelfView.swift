import SwiftUI
import UniformTypeIdentifiers
import FolioCore
import FolioReader

/// The window while a Bookshelf item is selected in the sidebar: the Note list and editor columns merge into one
/// reading area (cover grid → reader).
struct BookshelfMainView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 300)
        } detail: {
            if let book = store.shelf.openBook {
                BookReaderView(book: book)
                    .id(store.shelf.readerToken)
            } else {
                BookshelfView()
            }
        }
        .sheet(isPresented: $store.isSearchPresented) {
            SearchView()
        }
        // Switching to Notes closes the Book (saving its Reading position now).
        .onDisappear { store.closeBook() }
        .alert("导入书", isPresented: Binding(
            get: { store.shelf.notice != nil },
            set: { if !$0 { store.shelf.notice = nil } }
        )) {
            Button("好") { store.shelf.notice = nil }
        } message: {
            Text(store.shelf.notice ?? "")
        }
    }
}

/// The cover grid: all Books, or Currently reading. Drop EPUB / PDF files here to import them.
struct BookshelfView: View {
    @Environment(AppStore.self) private var store
    @State private var isDropTargeted = false

    private var showsCurrentlyReading: Bool { store.sidebarSelection == .currentlyReading }
    private var books: [Book] { showsCurrentlyReading ? store.shelf.currentlyReading : store.shelf.books }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 24, alignment: .top)], spacing: 28) {
                ForEach(books) { book in
                    BookCoverCell(book: book)
                }
            }
            .padding(24)
        }
        .overlay {
            if books.isEmpty {
                if showsCurrentlyReading {
                    ContentUnavailableView("还没有正在读的书", systemImage: "book",
                                           description: Text("打开过、还没标为读完的书会出现在这里"))
                } else {
                    ContentUnavailableView("书架是空的", systemImage: "books.vertical",
                                           description: Text("把 EPUB 或 PDF 拖到这里，或者用「文件 › 导入书…」"))
                }
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let books = urls.filter { $0.isFileURL && BookFormat(pathExtension: $0.pathExtension) != nil }
            store.importBooks(books)
            return !books.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .navigationTitle(showsCurrentlyReading ? "正在读" : "全部书籍")
        .toolbar {
            ToolbarItem {
                Button("导入书", systemImage: "plus") { store.chooseBooksToImport() }
                    .help("导入 EPUB 或 PDF（⌘⇧I）")
            }
        }
    }
}

struct BookCoverCell: View {
    @Environment(AppStore.self) private var store
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BookCover(book: book)
                .frame(height: 190)
                .frame(maxWidth: .infinity)
            Text(book.title)
                .font(.callout.weight(.medium))
                .lineLimit(2)
            if let author = book.author {
                Text(author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if book.isFinished {
                Label("读完", systemImage: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { store.open(book) }
        .contextMenu {
            Button("打开", systemImage: "book") { store.open(book) }
            Button(book.isFinished ? "取消读完" : "标为读完",
                   systemImage: book.isFinished ? "circle" : "checkmark.circle") {
                store.setFinished(!book.isFinished, for: book)
            }
            Divider()
            Button("移到废纸篓", systemImage: "trash", role: .destructive) { store.deleteBook(book) }
        }
        .help(book.title)
    }
}

/// The cached cover, or a placeholder with the title.
struct BookCover: View {
    let book: Book

    var body: some View {
        Group {
            if let url = book.coverURL, let image = Image(coverAt: url) {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(radius: 3, y: 2)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: book.format == .pdf ? "doc.richtext" : "book.closed")
                                .font(.title)
                            Text(book.title)
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .lineLimit(4)
                        }
                        .foregroundStyle(.secondary)
                        .padding(10)
                    }
            }
        }
    }
}

/// The reading area for one Book: a bar with "back to the Bookshelf" and Finished, and the format's reader.
struct BookReaderView: View {
    @Environment(AppStore.self) private var store
    let book: Book

    var body: some View {
        content
            .navigationTitle(book.title)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button("书架", systemImage: "chevron.backward") { store.closeBook() }
                        .help("回到书架")
                }
                ToolbarItem {
                    Toggle(isOn: Binding(get: { book.isFinished }, set: { store.setFinished($0, for: book) })) {
                        Label("读完", systemImage: "checkmark.circle")
                    }
                    .help(book.isFinished ? "取消读完标记" : "标为读完")
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if store.shelf.openBookIsDownloading {
            ProgressView("下载中…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let url = store.shelf.openBookURL {
            switch book.format {
            case .pdf:
                PDFReaderView(url: url, initialPosition: store.shelf.initialPosition) { position in
                    store.readingPositionDidChange(position)
                }
            case .epub:
                // Ticket #7: replace with
                // `EPUBReaderView(book:, url:, initialPosition: store.shelf.initialPosition) { store.readingPositionDidChange($0) }`
                // reporting `.epub(spine:progression:)` on every page turn.
                ContentUnavailableView("EPUB 阅读器即将推出", systemImage: "book.closed",
                                       description: Text(book.title))
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct BookSearchRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: book.format == .pdf ? "doc.richtext" : "book.closed")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(.headline)
                    .lineLimit(1)
                if let author = book.author {
                    Text(author)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text(book.format == .pdf ? "PDF" : "EPUB")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
