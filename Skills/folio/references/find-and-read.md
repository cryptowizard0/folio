# Finding and reading Notes

## Search

```sh
folio search "季度计划" --json                    # Notes (Title and body) and Books (title, author)
folio search "复盘" --type note --notebook 工作 --json
```

Each Note hit has `id`, `title`, `notebook`, `modified` and a `snippet` around the match. Chinese and one- or two-character queries work. To dig further, search with a narrower phrase or another wording rather than reading every hit.

## Browse

```sh
folio status --json                                 # every Notebook with its Note count
folio note list --notebook 工作 --limit 20 --json   # Pinned first, then newest
folio note list --tag 项目 --json                  # by front matter tags
```

`note list` returns `{total, offset, notes}`. Page with `--limit` and `--offset` instead of listing everything in a big Vault.

### By modification time

```sh
folio note list --modified-since 7d --json                                  # the last 7 days (also 12h, 2w)
folio note list --modified-since 2026-11-01 --modified-before 2026-12-01 --json   # November
```

- A duration counts back from now; a date `YYYY-MM-DD` means local midnight. The range includes `--modified-since` and excludes `--modified-before`, so `--modified-before` takes the day after the last one you want.
- A calendar period ("this week", "上个月") needs dates: work them out from today's date. "最近" / "recently" is a duration.
- It's the file's modification time: a Note edited this week counts even if it was written long ago. Pinning and moving don't change it.
- `modified` in the output is UTC (`…Z`); convert before telling the user a day.
- Combines with `--notebook`, `--tag`, `--pinned`, `--sort`, `--limit`, `--offset`. A malformed value exits 2 with examples in `hint`.

## Read

```sh
folio note get 'Notebooks/工作/周报.md' --json
folio note get --notebook 工作 --title 周报 --json
```

The result has `content` (the body, without front matter) and `revision`, which an edit needs.

A long Note costs context to read whole. Take its outline first, then only the lines you need:

```sh
folio note get <id> --outline --json      # headings with their line numbers
folio note get <id> --lines 120:180 --json
```

`--raw` shows the whole file with its front matter, for reading only.

## Read several Notes at once

```sh
folio note mget 'Notebooks/工作/周报.md' 'Notebooks/工作/季度计划.md' --max-chars 3000 --json
folio note mget <id> <id> … --outline --json
```

One process for many Notes. It takes ids only (no `--title`, `--lines` or `--raw`), and reads the files directly, so it takes no `--no-sync`. Use either `--outline` or `--max-chars`, not both.

It prints `{notes, errors}` on stdout, whatever the exit code:

- `notes`: each Note as `note get --json` prints it, in the order you gave. With `--max-chars n`, a Note longer than `n` characters has its `content` cut and carries `truncated: true` and `totalChars` (its full length); read the rest with `note get <id> --outline` and `--lines`. With `--outline`, each Note has `outline` instead of `content`; a Note without headings has an empty `outline`.
- `errors`: one per Note that couldn't be read, `{id, code, message, hint?}` with the same `code` as `note get` would give for it (`not_found`, `not_downloaded`, …).

| Exit | Meaning | What to do |
|---|---|---|
| 0 | Every Note read; `errors` is empty. | Use `notes`. |
| 10 (`partial`) | Some read, some in `errors`. | Use `notes`, handle each error by its `code` as in SKILL.md's error table, and tell the user which Notes you couldn't read. |
| other | None read: the first error's exit code; `notes` is empty. | Handle `errors` the same way. |

## Similar Notes

```sh
folio note related 'Notebooks/工作/架构复盘.md' --limit 10 --json
folio note related --notebook 工作 --title 架构复盘 --json
```

Finds the Notes sharing the most words with this one (Title and body; computed on this Mac, Chinese two-character words included). Address the Note as for `note get`; `--limit` defaults to 10. Prints `{note, notes}`: `note` is `{id, title, notebook}` of the Note you asked about; `notes` are the candidates, best first, each `{id, title, notebook, score, snippets}`. `score` ranks candidates within one run only; `snippets` are the candidate's lines sharing the most words. The Note itself, Notes in the Trash and Notes sharing no word are left out, so `notes` can be empty.

## Several queries in a row

Every `search`, `note list`, `note related` and `status` first checks the disk for changes, which takes about a second in a big Vault. For a batch of queries:

```sh
folio sync --json
folio search "A" --no-sync --json
folio search "B" --no-sync --json
```

Results may then miss changes made after the `sync`. Run `sync` again before acting on them if the user may be editing meanwhile.
