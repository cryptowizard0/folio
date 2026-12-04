import Foundation
import Testing
import FolioReader

/// EPUB parsing against the sample books in Fixtures/ (sources next to them; rebuild with make-fixtures.sh).
/// - sample-epub3.epub: package in OEBPS/, Chinese metadata, nav.xhtml *and* a decoy toc.ncx, a `linear="no"`
///   item, a spine itemref with no manifest item, and a chapter whose file name needs percent-encoding.
/// - sample-epub2.epub: package at the archive root, NCX table of contents, cover via `<meta name="cover">`.
@Suite struct EPUBBookTests {
    static func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "epub", subdirectory: "Fixtures"))
    }

    static func epub3() throws -> EPUBBook { try EPUBBook.open(try fixture("sample-epub3")) }
    static func epub2() throws -> EPUBBook { try EPUBBook.open(try fixture("sample-epub2")) }

    @Test func epub3ChaptersFollowTheSpineOrder() throws {
        let book = try Self.epub3()
        #expect(book.spine.map(\.path) == [
            "OEBPS/text/ch1.xhtml",
            "OEBPS/text/ch2.xhtml",
            "OEBPS/text/notes.xhtml",
            "OEBPS/text/chapter three.xhtml",
        ])
    }

    @Test func linearNoItemsStayInReadingOrderMarkedNonLinear() throws {
        let book = try Self.epub3()
        #expect(book.spine.map(\.isLinear) == [true, true, false, true])
    }

    @Test func epub3TableOfContentsComesFromNavNotNCX() throws {
        let book = try Self.epub3()
        #expect(book.toc == [
            EPUBBook.TOCEntry(title: "第一章", path: "OEBPS/text/ch1.xhtml", fragment: nil, spineIndex: 0),
            EPUBBook.TOCEntry(title: "第二章 开端", path: "OEBPS/text/ch2.xhtml", fragment: "s1", spineIndex: 1, children: [
                EPUBBook.TOCEntry(title: "第二章 第二节", path: "OEBPS/text/ch2.xhtml", fragment: "s2", spineIndex: 1),
            ]),
            EPUBBook.TOCEntry(title: "第三章", path: "OEBPS/text/chapter three.xhtml", fragment: nil, spineIndex: 3),
        ])
    }

    @Test func epub2WithPackageAtTheArchiveRootReadsSpineAndNCXTableOfContents() throws {
        let book = try Self.epub2()
        #expect(book.spine.map(\.path) == ["Text/ch1.xhtml", "Text/ch2.xhtml"])
        #expect(book.toc == [
            EPUBBook.TOCEntry(title: "Chapter 1", path: "Text/ch1.xhtml", fragment: nil, spineIndex: 0),
            EPUBBook.TOCEntry(title: "Chapter 2", path: "Text/ch2.xhtml", fragment: "s1", spineIndex: 1, children: [
                EPUBBook.TOCEntry(title: "Section 2.2", path: "Text/ch2.xhtml", fragment: "s2", spineIndex: 1),
            ]),
        ])
    }

    @Test func epub3MetadataReadsTitleAuthorsAndLanguage() throws {
        let book = try Self.epub3()
        #expect(book.metadata == EPUBBook.Metadata(
            title: "测试书 EPUB3", authors: ["作者甲", "作者乙"], language: "zh-CN",
            identifier: "urn:uuid:00000000-0000-0000-0000-000000000003"))
    }

    @Test func epub2MetadataReadsTitleAuthorAndLanguage() throws {
        let book = try Self.epub2()
        #expect(book.metadata == EPUBBook.Metadata(
            title: "Test Book EPUB2", authors: ["Author B"], language: "en",
            identifier: "urn:uuid:00000000-0000-0000-0000-000000000002"))
    }

    @Test func epub3CoverIsTheManifestItemMarkedCoverImage() throws {
        #expect(try Self.epub3().coverPath == "OEBPS/images/cover.png")
    }

    @Test func epub2CoverIsTheItemNamedByTheCoverMeta() throws {
        #expect(try Self.epub2().coverPath == "Images/cover.jpg")
    }

    @Test func bookMetadataForAnEPUBHasTitleAuthorsAndTheCoverImageAsStored() throws {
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

    @Test func anUnpackedEPUBParsesTheSameAndHasEveryChapterOnDisk() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "unpacked-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try EPUBBook.unpack(try Self.fixture("sample-epub3"), into: directory)

        let unpacked = try EPUBBook.open(unpackedAt: directory)
        #expect(unpacked == (try Self.epub3()))
        for item in unpacked.spine {
            #expect(FileManager.default.fileExists(atPath: directory.appending(path: item.path).path(percentEncoded: false)))
        }
    }

    @Test func aFileThatIsNotAnEPUBFailsToOpen() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "not-an-epub-\(UUID().uuidString).epub")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: (any Error).self) { try EPUBBook.open(url) }
        #expect(BookMetadata.read(from: url, format: .epub) == BookMetadata())
    }
}
