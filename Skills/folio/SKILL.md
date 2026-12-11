---
name: folio
description: "Read and change the user's Folio notes and books with the `folio` CLI. Use when the user mentions Folio, or their notes, Notebooks or Inbox (笔记、笔记本、收件箱): search or read notes, summarize recent notes or across several notes (总结最近的笔记、跨笔记总结), find connections between notes (找笔记之间的联系), save something as a note, append to or edit a note, organize or clean up the Inbox, move, rename, pin or delete notes, restore from the Trash (废纸篓), or check what they are reading on the Bookshelf (书架)."
---

# Folio

Folio is the user's Markdown notebook and reader for EPUB and PDF Books. All of it lives in one folder, the **Vault**, as plain files that the Folio app (and iCloud) may be using at this moment. Go through `folio` for every read and write in the Vault: it keeps Folio's rules, the app's live view and its conflict protection intact, where `cat`, `sed`, `mv` or `rm` on the files would quietly break them.

## Folio's words

Use these with the user and in commands; the user may say the Chinese names.

- **Vault** (资料库): the folder. `folio status --json` shows its path and contents.
- **Notebook** (笔记本): one level only, never nested.
- **Inbox** (收件箱): the fixed Notebook that new Notes go to when no Notebook is given. It can't be renamed or deleted.
- **Note** (笔记): one Markdown file. Its **id** is its path in the Vault, `Notebooks/<Notebook>/<Title>.md`.
- **Title** (标题): the Note's name; its file is named after it. It is separate from any `# heading` in the body.
- **Pinned** (置顶): sorts a Note first; pinning doesn't modify the Note.
- **Trash** (废纸篓): where deleted Notes, Notebooks and Books wait 30 days, restorable.
- **Attachment** (附件): an image in `Attachments/`, shared by the whole Vault.
- **Book** (书) on the **Bookshelf** (书架): an imported EPUB or PDF, with a **Reading position**, **Currently reading** and **Finished**.
- **Conflict copy** (冲突副本): a separate Note the app makes when two edits of one Note collide.

## Rules folio enforces (plan around them)

- A rename or move gives the Note a new id. Use the id the command prints, never one you build yourself.
- A clashing Title gets a number suffix (`周报 2`); characters a file name can't hold become `-`.
- Folio writes no YAML front matter. A body you write starts with content, never with a `---` front matter block; front matter already on disk is kept as is (`note get --raw` shows it).
- Inbox can't be renamed or deleted.
- Deleting moves to the Trash. Attachments stay when their Note is deleted.

## How to call folio

- Add `--json` to every command and read stdout. Judge success by the exit code: on success stderr can still carry macOS log lines. In particular, a move, rename, delete or Trash restore prints `NSFileSandboxingRequestRelatedItemExtension: Failed to issue extension …` (macOS telling the sandboxed Folio app about the move); ignore it.
- Flags and values: `folio <command> --help` is the source of truth. Check it before guessing.
- Pass any text you write (body, append, replacement) on stdin: `--body-stdin` or `--append-stdin` with a quoted heredoc (`<<'EOF'`), so backticks, `$` and quotes reach the Note unchanged.
- To change an existing Note: `folio note get <id> --json`, take its `revision`, then `folio note edit <id> ... --if-match <revision>`. Prefer `--append` or `--replace` over rewriting the whole body.
- Several queries in a row: run `folio sync` once, then pass `--no-sync` to the rest (`note mget` reads the files directly and takes no `--no-sync`).
- Find a Note by id, or by `--notebook <name> --title <title>`. `--title` alone looks across the whole Vault.
- **Confirm before risky changes.** For `note edit` that rewrites the whole body or uses `--replace-all`, `note move`, `note delete`, `notebook delete` and `book delete`: run it with `--dry-run`, show the user what will happen, and run it for real once they agree. Empty the Trash only when the user asks for exactly that: `folio trash empty --dry-run`, show the list, then `--confirm` after they agree.

## When folio fails

Errors come on stderr as `{"error": {"code", "message", "hint", …}}`. Read `hint` first. `note mget` is the exception: it lists each Note it couldn't read in `errors` on stdout, with the same fields plus `id`.

| Exit | code | What to do |
|---|---|---|
| 2 | `invalid_arguments` | Check `folio <command> --help` and fix the call. A body starting with front matter also lands here: drop the front matter. |
| 3 | `not_found` | Look the name up with `folio search` or `note list` / `notebook list` and retry. For `--replace`: the text isn't in the body; read the Note again. |
| 4 | `revision_mismatch` | The Note changed since you read it (often the user, in the app). Read it again, redo your change on the new text, retry with the new `revision`. Keep `--if-match`. |
| 5 | `ambiguous` | Several Notes match; `candidates` lists their ids. Pick by id, asking the user when the choice isn't obvious. For `--replace`: quote more surrounding text so it matches once. |
| 6 | `vault_missing` | No Vault configured. Ask the user to open Folio → Settings → 命令行与 Agent and run the setup command shown there, or for the Vault path to pass as `--vault`. `folio init` is only for a brand-new Vault the user asked for. |
| 7 | `not_downloaded` | iCloud hasn't downloaded that file yet. Tell the user; opening it in Folio or Finder downloads it. Retry after. |
| 8 | `protected` | Inbox can't be renamed or deleted. Tell the user. |
| 9 | `permission_denied` / `io_error` | macOS denied access (the user can allow the terminal under Privacy & Security → Files and Folders), or another folio held the index: retry once. |
| 10 | (none) | Only from `note mget`: some Notes were read, the rest are in `errors`; there is no error object of its own on stderr. Use what was read, handle each error by its own `code` as in this table, and tell the user which Notes are missing. When none could be read, the exit code is the first error's instead. |
| 1 | `internal_error` | Report the message to the user. |

## Workflows

Load the one the task needs:

- Finding and reading Notes, long Notes, tags, Notes modified in a time range, reading several at once (`note mget`), similar Notes (`note related`) → [references/find-and-read.md](references/find-and-read.md)
- Summarizing: recent Notes ("what did I write this week"), or what several Notes say → [references/summarize.md](references/summarize.md)
- Connections: which Notes relate to a Note, or how several Notes are linked → [references/connections.md](references/connections.md)
- Saving new Notes, appending, editing, adding images → [references/write-and-edit.md](references/write-and-edit.md)
- Organizing: Inbox clean-up, moving, renaming, pinning, Notebooks, deleting, the Trash → [references/organize.md](references/organize.md)
- Books: what the user is reading, Reading position, importing → [references/books.md](references/books.md)
