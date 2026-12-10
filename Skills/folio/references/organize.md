# Organizing Notes, Notebooks and the Trash

Every change here is one the user sees in their notebook. Propose the plan first and carry it out once they agree.

## Clean up the Inbox

1. `folio sync --json`, then `folio note list --notebook 收件箱 --no-sync --json` (page with `--limit` / `--offset`) and `folio notebook list --json`.
2. Read what you need to decide where each Note belongs: the `snippet`, or `note get <id> --outline --json` for long ones.
3. Show the user a plan as a table: Note → target Notebook (marking any new Notebook), plus Notes to rename or delete. Wait for their answer.
4. Carry out the agreed plan one Note at a time, using each Note's id:
   - `folio notebook create <name> --json` for new Notebooks;
   - `folio note move <id> --to <Notebook> --dry-run --json` then without `--dry-run`;
   - `folio note rename <id> <new title> --json`;
   - `folio note delete <id> --dry-run --json` then without `--dry-run`.
5. Report what moved where, with the final Titles (a clash adds a suffix such as ` 2`).

If a step fails, stop and tell the user which steps already ran. Re-list the Inbox before retrying: ids change when Notes move.

## Single changes

- Move: `folio note move <id> --to <Notebook> --dry-run --json`, then for real. Pinned state, modification time and image links are kept.
- Rename: `folio note rename <id> "<new title>" --json`. The body, including its `# heading`, stays as it is.
- Pin: `folio note pin <id>` / `folio note unpin <id>`. The Note itself isn't modified.
- Notebooks: `folio notebook create|rename|delete`. Notebooks are one level; Inbox can't be renamed or deleted. `notebook delete --dry-run` lists every Note that would go to the Trash with it: show that list before deleting.

## Deleting and the Trash

- `folio note delete <id>` moves the Note to the Trash; the output names the `trashItem` and the restore command.
- `folio trash list --json` shows what is there. `folio trash restore <trashId> --json` puts an item back; a missing Notebook is re-created, a taken name gets a suffix.
- Emptying the Trash deletes for good. Do it only when the user asks for exactly that: `folio trash empty --dry-run --json`, show the list, then `folio trash empty --confirm --json` after they agree.
