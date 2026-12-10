# Saving and editing Notes

## Save something as a new Note

```sh
folio note create --notebook 工作 --title "周会纪要 12-09" --body-stdin --json <<'EOF'
## 结论
- 下周发版
EOF
```

- Without `--notebook` the Note goes to the Inbox. Check the Notebook exists first (`folio notebook list --json`); create one only if the user wants it (`folio notebook create <name>`).
- The printed `id` and `title` may differ from what you asked for (`周会纪要 12-09 2` when the Title was taken). Tell the user the real Title.
- The Title is the Note's name. A `# heading` in the body is optional and doesn't change it.

## Add to an existing Note

Appending is the cheapest edit: it needs nothing but the new text.

```sh
folio note get --notebook 日记 --title 2026-12 --json        # take "revision"
folio note edit --notebook 日记 --title 2026-12 --if-match <revision> --append-stdin --json <<'EOF'
- 12-09 跑了 5 公里
EOF
```

The text goes on a line of its own at the end of the body: folio adds a newline before it if the body doesn't end with one, and after it if your text doesn't. Don't add separating newlines yourself; to leave a blank line before the new text, start it with an empty line.

## Change part of a Note

Read it, then replace one exact passage:

```sh
folio note get <id> --json
folio note edit <id> --if-match <revision> --replace "旧的那句话" --with "新的那句话" --json
```

- The old text must occur exactly once. Quote enough of it to be unique (exit 5 lists how many times it occurs), or use `--replace-all` after a `--dry-run` the user has seen.
- For text with quotes, backticks or `$`, or several lines, write the new body with `--body-stdin` instead, after a `--dry-run` the user has seen: it replaces the whole body.

## The edit failed with exit 4

Someone changed the Note after you read it, usually the user in the Folio app. Their change is on disk now. Read the Note again, apply your change to the new text, and retry with the new `revision`. If the user had unsaved typing in the app at that moment, the app keeps it and saves your version as a Conflict copy: nothing is lost, and the user decides which to keep.

## Add an image

```sh
folio attachment add ~/Desktop/chart.png --note <id> --json
```

This stores the image in `Attachments/` and prints `markdown` (`![](../../Attachments/…)`). The Note itself doesn't change: insert the `markdown` with `note edit --append` or `--replace`. The link is relative to that Note's folder, so it only works inside that Note.
