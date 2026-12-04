// FolioReader: e-book support that does not depend on AppKit/UIKit.
// - Book state model (synced via `.folio/books/<bookId>.json`): `BookID`, `BookFormat`, `ReadingPosition`, `BookState`.
// - EPUB package parsing: `EPUBBook` (container → OPF → spine, manifest, metadata, cover; TOC from nav or NCX),
//   plus unpacking for the reader.
// - Metadata read at import: `BookMetadata` (PDF via CoreGraphics; EPUB via `EPUBBook`).
public enum FolioReader {}
