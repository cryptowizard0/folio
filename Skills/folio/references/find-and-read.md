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

## Several queries in a row

Every `search`, `note list` and `status` first checks the disk for changes, which takes about a second in a big Vault. For a batch of queries:

```sh
folio sync --json
folio search "A" --no-sync --json
folio search "B" --no-sync --json
```

Results may then miss changes made after the `sync`. Run `sync` again before acting on them if the user may be editing meanwhile.
