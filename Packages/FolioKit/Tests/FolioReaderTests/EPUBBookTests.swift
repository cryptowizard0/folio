import Foundation
import Testing
import FolioReader

/// EPUB parsing against the sample books in Fixtures/ (sources next to them; rebuild with make-fixtures.sh).
/// - sample-epub3.epub: package in OEBPS/, Chinese metadata, nav.xhtml *and* a decoy toc.ncx, a `linear="no"`
///   item, a spine itemref with no manifest item, and a chapter whose file name needs percent-encoding.
/// - sample-epub2.epub: package at the archive root, NCX table of contents, cover via `<meta name="cover">`.
@Suite("EPUB 格式的 Book")
struct EPUBBookTests {
    static func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "epub", subdirectory: "Fixtures"))
    }

    static func epub3() throws -> EPUBBook { try EPUBBook.open(try fixture("sample-epub3")) }
    static func epub2() throws -> EPUBBook { try EPUBBook.open(try fixture("sample-epub2")) }

    @Test("EPUB 3 的 Book：章节按 spine 的顺序排列")
    func epub3ChaptersFollowTheSpineOrder() throws {
        let book = try Self.epub3()
        #expect(book.spine.map(\.path) == [
            "OEBPS/text/ch1.xhtml",
            "OEBPS/text/ch2.xhtml",
            "OEBPS/text/notes.xhtml",
            "OEBPS/text/chapter three.xhtml",
        ])
    }

    @Test("linear=\"no\" 的章节留在阅读顺序里，标为非线性")
    func linearNoItemsStayInReadingOrderMarkedNonLinear() throws {
        let book = try Self.epub3()
        #expect(book.spine.map(\.isLinear) == [true, true, false, true])
    }

    @Test("EPUB 3 的 Book：目录取自 nav 文档，不取 NCX")
    func epub3TableOfContentsComesFromNavNotNCX() throws {
        let book = try Self.epub3()
        #expect(book.toc == [
            EPUBBook.TOCEntry(title: "第一章", path: "OEBPS/text/ch1.xhtml", fragment: nil, spineIndex: 0),
            EPUBBook.TOCEntry(title: "第二章 开端", path: "OEBPS/text/ch2.xhtml", fragment: "s1", spineIndex: 1, children: [
                EPUBBook.TOCEntry(title: "第二章 第二节", path: "OEBPS/text/ch2.xhtml", fragment: "s2", spineIndex: 1),
            ]),
            EPUBBook.TOCEntry(title: "第三章", path: "OEBPS/text/chapter three.xhtml", fragment: nil, spineIndex: 3),
        ])
    }

    @Test("EPUB 2 的 Book（包文件在压缩包根目录）：读出 spine 和 NCX 目录")
    func epub2WithPackageAtTheArchiveRootReadsSpineAndNCXTableOfContents() throws {
        let book = try Self.epub2()
        #expect(book.spine.map(\.path) == ["Text/ch1.xhtml", "Text/ch2.xhtml"])
        #expect(book.toc == [
            EPUBBook.TOCEntry(title: "Chapter 1", path: "Text/ch1.xhtml", fragment: nil, spineIndex: 0),
            EPUBBook.TOCEntry(title: "Chapter 2", path: "Text/ch2.xhtml", fragment: "s1", spineIndex: 1, children: [
                EPUBBook.TOCEntry(title: "Section 2.2", path: "Text/ch2.xhtml", fragment: "s2", spineIndex: 1),
            ]),
        ])
    }

    @Test("EPUB 3 的 Book：读出书名、多位作者和语言")
    func epub3MetadataReadsTitleAuthorsAndLanguage() throws {
        let book = try Self.epub3()
        #expect(book.metadata == EPUBBook.Metadata(
            title: "测试书 EPUB3", authors: ["作者甲", "作者乙"], language: "zh-CN",
            identifier: "urn:uuid:00000000-0000-0000-0000-000000000003"))
    }

    @Test("EPUB 2 的 Book：读出书名、作者和语言")
    func epub2MetadataReadsTitleAuthorAndLanguage() throws {
        let book = try Self.epub2()
        #expect(book.metadata == EPUBBook.Metadata(
            title: "Test Book EPUB2", authors: ["Author B"], language: "en",
            identifier: "urn:uuid:00000000-0000-0000-0000-000000000002"))
    }

    @Test("EPUB 3 的 Book：封面是 manifest 里标为 cover-image 的条目")
    func epub3CoverIsTheManifestItemMarkedCoverImage() throws {
        #expect(try Self.epub3().coverPath == "OEBPS/images/cover.png")
    }

    @Test("EPUB 2 的 Book：封面是 cover meta 指向的条目")
    func epub2CoverIsTheItemNamedByTheCoverMeta() throws {
        #expect(try Self.epub2().coverPath == "Images/cover.jpg")
    }

    @Test("导入 Book 时读到的元数据：书名、作者和原样的封面图片")
    func bookMetadataForAnEPUBHasTitleAuthorsAndTheCoverImageAsStored() throws {
        let metadata = BookMetadata.read(from: try Self.fixture("sample-epub3"), format: .epub)
        let source = try #require(Bundle.module.url(
            forResource: "cover", withExtension: "png", subdirectory: "Fixtures/epub3/OEBPS/images"))
        #expect(metadata.title == "测试书 EPUB3")
        #expect(metadata.author == "作者甲、作者乙")
        #expect(metadata.cover == (try Data(contentsOf: source)))
        #expect(metadata.coverExtension == "png")

        let epub2 = BookMetadata.read(from: try Self.fixture("sample-epub2"), format: .epub)
        #expect(epub2.author == "Author B")
        #expect(epub2.coverExtension == "jpg")
    }

    @Test("解压后的 Book 解析结果相同，每个章节都在磁盘上")
    func anUnpackedEPUBParsesTheSameAndHasEveryChapterOnDisk() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "unpacked-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try EPUBBook.unpack(try Self.fixture("sample-epub3"), into: directory)

        let unpacked = try EPUBBook.open(unpackedAt: directory)
        #expect(unpacked == (try Self.epub3()))
        for item in unpacked.spine {
            #expect(FileManager.default.fileExists(atPath: directory.appending(path: item.path).path(percentEncoded: false)))
        }
    }

    @Test("不是 EPUB 的文件打不开，也读不出元数据")
    func aFileThatIsNotAnEPUBFailsToOpen() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "not-an-epub-\(UUID().uuidString).epub")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: (any Error).self) { try EPUBBook.open(url) }
        #expect(BookMetadata.read(from: url, format: .epub) == BookMetadata())
    }
}
