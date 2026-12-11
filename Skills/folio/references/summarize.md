# Summarizing Notes

For "总结一下我最近的笔记", "what did I write last month", or "sum up my Notes on X". The commands are in [find-and-read.md](find-and-read.md).

## 1. Pin down the scope

Turn the request into a list of Note ids:

- A time ("最近", "这周", "上个月"): `folio note list --modified-since … [--modified-before …] --json`. Add `--notebook` or `--tag` if the user named one.
- A topic: `folio search "<topic>" --type note --json`, with a second wording if the first misses.
- Both: list by time, then keep the hits that are on the topic, or search and keep the hits whose `modified` falls in the range.

```sh
folio sync --json
folio note list --modified-since 2026-11-01 --modified-before 2026-12-01 --no-sync --limit 50 --json
folio search "复盘" --type note --no-sync --json
```

Check `total`. When it is more than you can read well (a few dozen), tell the user how many Notes there are and agree on a narrower scope (one Notebook, a shorter range) or on summarizing from the `snippet`s only. The scope is done when you have the full id list, paged through with `--offset` if needed.

## 2. Read in batches

```sh
folio note mget <id> <id> … --max-chars 3000 --json
```

Ten to twenty ids per call. Short Notes come back whole. For each Note with `truncated: true`, read the rest by its structure:

```sh
folio note get <id> --outline --json       # headings and their line numbers
folio note get <id> --lines 40:120 --json  # the sections you need
```

With an empty `outline` (no headings), read it in `--lines` chunks; `lines.total` in the output is the Note's length in lines.

On exit 10, or any `errors`: keep what was read and note each failed id with its `code`. `not_downloaded` → tell the user those Notes are still in iCloud; `not_found` → the Note moved or was deleted since you listed it: list again.

## 3. Write the summary

- Group by theme or by Notebook, whichever the content suggests, and lead with the main points.
- Name each Note you draw on by its Title, with its id, so the user can open it.
- End with what you left out: Notes you couldn't read (with the reason), and Notes you summarized from a part only.

Every Note in the scope ends up either in the summary or in that list.

To keep the summary as a Note, ask first, then follow [write-and-edit.md](write-and-edit.md).
