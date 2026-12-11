# Finding connections between Notes

For "这篇和哪些旧笔记有关", "这几篇笔记有什么联系", or "what else have I written about this". The commands are in [find-and-read.md](find-and-read.md).

## 1. Find the starting Note

Get its id: from the user, `folio search`, or `--notebook … --title …`. When the user names several Notes and asks how they connect, take all their ids and go to step 3; add step 2 for each only if they also want related Notes beyond that set.

## 2. Gather candidates two ways

```sh
folio sync --json
folio note related <id> --limit 10 --no-sync --json
folio search "<key term>" --type note --no-sync --json
```

- `note related` finds Notes sharing many words with this one. Its `snippets` show the shared lines.
- `search` catches what shared words miss: a synonym, a name, the other language. Search two or three key terms of the starting Note, taken from its Title and headings (`note get <id> --outline --json`).

Merge the candidates by id. A high `score` means many shared words, not yet a connection.

## 3. Read and judge

```sh
folio note mget <starting id> <candidate id> … --max-chars 3000 --json
```

Read the starting Note and the candidates together. Keep a candidate only when the text shows a real link: the same project, person, decision, question, or one Note continuing, citing or contradicting another. Drop ones that merely share common words. For a `truncated` Note, read the relevant part with `note get <id> --outline` and `--lines`. On exit 10, handle `errors` as in [summarize.md](summarize.md) step 2.

## 4. Report

For each connection: both Notes by Title and id, what links them in one sentence, and the passage that shows it (quote it, or give its lines). Every claim names the ids it rests on, so the user can check it. Say so plainly when no candidate held up.
