// FolioReader: e-book support that does not depend on AppKit/UIKit.
// - Book state model (synced via `.folio/books/<bookId>.json`): `BookID`, `BookFormat`, `ReadingPosition`, `BookState`.
// - Metadata read at import: `BookMetadata` (PDF via CoreGraphics; EPUB via the minimal `EPUBMetadataReader`,
//   which ticket #7's full EPUB package parser replaces).
public enum FolioReader {}
