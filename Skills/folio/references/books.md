# Books on the Bookshelf

`folio` reads Book metadata and reading state. It can't read a Book's text.

## What is the user reading?

```sh
folio book list --reading --json      # Currently reading: opened, not Finished, most recent first
folio book list --finished --json
folio book info <bookId> --json       # adds the Reading position
```

`position.description` is the human form of the Reading position (a PDF page, or an EPUB chapter and how far into it). Quote that to the user rather than the raw numbers. `folio search "<title or author>" --type book --json` finds a Book by name.

## Change the Bookshelf

- Import: `folio book import ~/Downloads/book.epub --json` (EPUB or PDF). `alreadyOnShelf: true` is success: that Book is already there, and `book.id` is its id.
- Finished: `folio book finish <bookId>` marks it, `--undo` unmarks it. The user decides this; the Reading position doesn't.
- Delete: `folio book delete <bookId> --dry-run --json`, then for real once the user agrees. The Book goes to the Trash with its reading state, so `folio trash restore` brings both back.
