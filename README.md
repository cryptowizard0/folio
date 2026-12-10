<div align="center">

<img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="Folio App Icon" width="112" height="112" />

# Folio

**A fast, native macOS Markdown notebook & e-book reader — with a built-in CLI and AI Agent Skill**

Plain `.md` files · Seamless iCloud Drive sync · Zero lock-in · Millisecond search across 10,000 Notes

<p>
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-15.6%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 15.6+" />
  <img src="https://img.shields.io/badge/Swift-6-4F6BED?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-374151?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Data-Plain%20Markdown%20%2B%20iCloud-4F6BED?style=flat-square" alt="Plain Markdown" />
  <img src="https://img.shields.io/badge/NEW-Built--in%20CLI%20%26%20Agent%20Skill-F0883E?style=flat-square" alt="Built-in CLI and Agent Skill" />
</p>

<p>
  <a href="#features">Features</a> ·
  <a href="#new-built-in-cli-and-ai-agent">CLI &amp; AI Agent</a> ·
  <a href="#benchmarks">Benchmarks</a> ·
  <a href="#vault-structure">Vault Structure</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#roadmap">Roadmap</a> ·
  <a href="#build-from-source">Development</a>
</p>

</div>

---

## Why Folio?

Taking notes and reading books should feel instant, calm, and completely yours.

Built natively in **Swift 6 + SwiftUI** with zero Electron overhead and no proprietary cloud database, Folio keeps your entire **Vault** in a plain folder you choose in Finder: **Notebooks** are folders, **Notes** are standard `.md` files, and **Books** live right alongside them. Write and read natively in Folio, open the exact same files in Obsidian or VS Code anytime, or let **Claude Code, Codex, and Antigravity** safely search, capture, and organize your Notes for you.

<p align="center">
  <img src="docs/images/screenshot.png" alt="Folio three-column macOS workspace: Notebooks, Note list, and Split Markdown editor & preview" width="100%" />
</p>

---

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📝 Focused Markdown Writing</h3>
      <ul>
        <li><strong>Classic three-column layout</strong>: Notebooks → Note list → Editor, with <strong>Pinned</strong> Notes, a fixed <strong>Inbox</strong>, and sorting by modified date or Title (with Chinese pinyin support)</li>
        <li><strong>Edit / Preview / Split</strong>: Switch View modes in one click (<code>⌘1</code> / <code>⌘2</code> / <code>⌘3</code>); new Notes open in Edit, existing Notes remember your Mac's last mode</li>
        <li><strong>TextKit 2 incremental highlighting</strong>: Re-styles only the edited paragraph so long Notes stay responsive; Preview renders full GFM (tables, task lists, code highlighting) with synced split scrolling</li>
        <li><strong>Frictionless image Attachments</strong>: Paste or drag images to store them in <code>Attachments/</code> with relative links that stay intact when moving Notes across Notebooks</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>📚 Integrated Bookshelf (EPUB &amp; PDF)</h3>
      <ul>
        <li><strong>Deduplicated imports</strong>: Content-hash Book IDs prevent duplicates and keep Reading positions even after renaming; browse <strong>Currently reading</strong> or all Books and mark <strong>Finished</strong> manually</li>
        <li><strong>Lightweight EPUB reader</strong>: Custom CSS multi-column horizontal pagination with table of contents, adjustable font scale &amp; line spacing, and White / Sepia / Dark reading themes</li>
        <li><strong>Native PDF reader</strong>: Powered by PDFKit with document outline, zoom controls, and single-page / continuous scroll modes</li>
        <li><strong>Cross-device Reading position sync</strong>: Stored per Book under <code>.folio/books/</code> so reading different Books on two Macs never conflicts</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🗂️ Plain Files &amp; Effortless Sync</h3>
      <ul>
        <li><strong>Zero lock-in, zero front matter pollution</strong>: Folio never writes YAML front matter into your Notes (existing front matter from other tools is preserved byte-for-byte)</li>
        <li><strong>iCloud Drive native sync</strong>: No account, no backend server — your Vault is a regular folder visible in Finder</li>
        <li><strong>Safe concurrency &amp; Conflict copies</strong>: All file I/O runs through <code>NSFileCoordinator</code>; external changes reload silently, and simultaneous edits preserve your draft while saving the other version as a <strong>Conflict copy</strong></li>
        <li><strong>30-day recoverable Trash</strong>: Deleted Notes, Notebooks, and Books move to <code>.Trash/</code> and can be restored to their original location in one click</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>⚡ Native Speed &amp; Full-Text Search</h3>
      <ul>
        <li><strong>Instant cold start</strong>: Ready to edit in <strong>260–340 ms</strong>, idling at around <strong>60 MB</strong> of memory</li>
        <li><strong>CJK-friendly full-text search</strong>: SQLite FTS5 <code>trigram</code> tokenizer (with automatic <code>LIKE</code> fallback for 1–2 character queries) searches 10,000 Notes in <strong>0.2–23 ms</strong></li>
        <li><strong>Unified search (<code>⌘K</code>)</strong>: Finds both Notes (Title + body) and Books (title + author) in one modal with grouped match snippets</li>
        <li><strong>Minimal footprint</strong>: Only 3 third-party dependencies (<code>swift-cmark</code>, <code>GRDB.swift</code>, <code>ZIPFoundation</code>)</li>
      </ul>
    </td>
  </tr>
</table>

---

## New: Built-in CLI and AI Agent

> **✨ Agent-Friendly Phase 1 is here.** `Folio.app` now ships with the `folio` CLI and an official Agent Skill bundled right inside the app — always version-matched out of the box.

Letting AI agents run raw `sed`, `mv`, or `rm` against your Vault risks breaking naming rules, dropping Pinned state, breaking Attachment paths, or overwriting unsaved edits in the app. With `folio`, **Claude Code, Codex, and Antigravity** become safe, first-class collaborators on your Vault.

### One-Step Setup

Open **Folio → Settings (`⌘,`) → Command Line & Agent**, click **Copy Command**, and run it in Terminal. It runs:

```sh
/Applications/Folio.app/Contents/MacOS/folio setup --vault '<path-to-your-vault>'
```

Safe and idempotent to re-run, `folio setup` handles three things automatically:

1. **Links the CLI**: Symlinks `~/.local/bin/folio` → `Folio.app/Contents/MacOS/folio` (customizable via `--bin-dir`, with a `PATH` hint if needed)
2. **Installs the Agent Skill**: Auto-detects installed agents and symlinks the bundled Skill so upgrading `Folio.app` upgrades the Skill automatically:
   - **Claude Code**: `~/.claude/skills/folio`
   - **Codex**: `~/.agents/skills/folio`
   - **Antigravity**: `~/.gemini/config/skills/folio`
   - Also supports `--skill-dir` for custom locations or `--copy` for agents that don't follow symlinks
3. **Sets your default Vault**: Writes `~/.config/folio/config.json` so you don't have to pass `--vault` on every command

### Just Ask Your Agent in Natural Language

Start a new Agent session and talk to your Vault directly:

- *"Search my Folio notes for Q4 retrospective"* → queries the FTS5 index in milliseconds with match snippets
- *"Save this meeting summary into my Work notebook"* → writes via stdin so backticks, `$VAR`, and code fences land untouched, and `Folio.app` refreshes live
- *"Help me clean up my Inbox"* → inspects snippets and outlines, proposes a plan table, previews changes with `--dry-run`, and moves/renames only after you confirm
- *"What books am I currently reading, and where did I leave off?"* → lists Currently reading Books with human-readable Reading positions (PDF page or EPUB chapter & position)
- *"Empty the Trash"* → always previews with `--dry-run` first and requires `--confirm` after your approval

### Everyday CLI Quick Reference

```sh
# Overview & Search
folio status                                          # Vault summary: Notebooks, Note counts, Books, Trash & iCloud state
folio search "roadmap" --json                         # Search Notes (Title + body) and Books (title + author)
folio note list --notebook Work --limit 20            # Paginated list (Pinned first, newest next; supports --tag)

# Token-efficient reading for long Notes
folio note get <NoteID> --outline                     # Read headings and line numbers first
folio note get <NoteID> --lines 10:40                 # Then fetch only the exact line range you need

# Safe writes & edits (optimistic locking)
echo "- Follow up on release checklist" | folio note edit <NoteID> --append-stdin --if-match <revision>
folio note edit <NoteID> --replace "old text" --with "new text" --if-match <revision>
folio attachment add ~/Desktop/chart.png --note <NoteID>

# Organize, Bookshelf & Trash (risky ops support --dry-run)
folio note move <NoteID> --to Archive --dry-run
folio book list --reading                             # Check Currently reading Books
folio book import ~/Downloads/book.epub               # Import EPUB/PDF with automatic deduplication
folio trash list && folio trash restore <TrashID>     # Inspect or restore Trash items
```

<details>
<summary><strong>Full command surface &amp; safety guardrails (click to expand)</strong></summary>

#### 11 Command Groups

| Group | Capabilities |
|---|---|
| `setup` / `init` / `config` | One-command CLI & Skill setup, initialize a new Vault, read/update default config |
| `status` / `sync` | Vault overview plus iCloud not-downloaded & unresolved-conflict counts; explicit index sync |
| `search` | Full-text search across Notes (Title + body) and Books (title + author), filterable by type & Notebook |
| `notebook` | `list` / `create` / `rename` / `delete` (protects Inbox from rename or deletion) |
| `note` | `list` / `get` / `create` / `edit` / `rename` / `move` / `pin` / `unpin` / `delete` |
| `attachment` | `add` stores an image in `Attachments/` and outputs the relative Markdown link |
| `book` | `list` / `info` / `import` / `finish` / `delete` |
| `trash` | `list` / `restore` / `empty` (`empty` strictly requires `--confirm`) |

#### 6 Safety Guardrails Built for Concurrency & Automation

- **Machine-first JSON contract**: Passing `--json` emits exactly one JSON document to stdout; errors go to stderr as `{"error": {"code", "message", "hint"}}` with deterministic exit codes (`0` ok, `2` invalid arguments, `3` not found, `4` revision mismatch, `5` ambiguous, `6` vault missing, `7` iCloud not downloaded, `8` protected, `9` permission/IO error).
- **Optimistic locking (`--if-match`)**: Fetch `revision` via `folio note get` before editing. If the file changed on disk in the meantime, `folio` aborts with `revision_mismatch` (exit `4`) instead of overwriting. If an edit collides with unsaved typing inside `Folio.app`'s 1-second autosave window, the app keeps your live draft and saves the CLI version as a **Conflict copy**.
- **No front matter pollution**: Existing YAML front matter on disk is preserved byte-for-byte; bodies starting with front matter are rejected.
- **Dry-run & Trash safety net**: Overwrites, moves, and deletions support `--dry-run`; deletes always go to 30-day **Trash**; `folio trash empty` requires explicit `--confirm`.
- **Isolated index outside the App Sandbox**: The unsandboxed CLI maintains its own cache index (`~/Library/Caches/folio-cli/`). Global queries incrementally reconcile by default; for batches, run `folio sync` once and pass `--no-sync` on subsequent queries (initial index of a 10,000-Note Vault takes ~15 seconds).
- **Self-documenting help & architecture**: Run `folio <subcommand> --help` for exact flags, and see [ADR 0002](docs/adr/0002-bundled-cli-with-separate-index.md) for the design rationale.

</details>

---

## Benchmarks

Measured on a Release Universal `.app` against a **10,000-Note Vault (15 MB of Markdown across 20 Notebooks)** on Apple M2 · 16 GB RAM · macOS 15.6. Full methodology and profiling notes are in [docs/perf.md](docs/perf.md):

| Metric | Target | Measured (10,000 Notes) | Status |
|---|---|---|---|
| **Cold launch to editable** | ≤ 500 ms | **260 – 340 ms** | ✅ Pass |
| **Full-text search (CJK + EN)** | ≤ 100 ms | **0.2 – 23 ms** (median) | ✅ Pass |
| **Switch Note (Edit / Split)** | ≤ 50 ms | **11 ms** (Edit) / **28 ms** (Split) | ✅ Pass |
| **Switch Note during background check** | ≤ 50 ms | **0.8 ms** (p95 1.0 ms) | ✅ Pass |
| **Idle memory (sandboxed)** | ≤ 80 MB | **58 – 62 MB** (at launch, virtualized `NSTableView`) | ✅ Pass |
| **Universal app bundle size** | ≤ 25 MB | **19.8 MB** (arm64 + x86_64, incl. CLI & Skill) | ✅ Pass (CI enforced) |

---

## Vault Structure

Everything lives as ordinary, human-readable files in your chosen folder:

```text
iCloud Drive/Folio/                     ← Your chosen Vault folder
├── Notebooks/
│   ├── 收件箱/                          ← Fixed Inbox (auto-created, cannot be renamed or deleted)
│   ├── Work/
│   │   └── Weekly Report 2026-W49.md   ← Title maps 1:1 to filename, plain Markdown
│   └── Reading Notes/
│       └── Sapiens Highlights.md
├── Attachments/
│   └── 20261204-153012-a1b2.png        ← Pasted/dropped images shared across the Vault
├── Books/
│   ├── Sapiens.epub                    ← Imported Book originals
│   └── SICP.pdf
├── .folio/
│   ├── pins.json                       ← Pinned Notes (pinning never alters Note mtime)
│   └── books/
│       └── <bookId>.json               ← Per-Book Reading position & Finished flag
└── .Trash/
    ├── manifest.json                   ← Original path & deletion timestamp (auto-purged after 30 days)
    └── <timestamp>-<original-name>/
```

---

## Keyboard Shortcuts

| Category | Shortcut | Action |
|---|---|---|
| **Create** | `⌘N` / `⌘⇧N` | New Note / New Notebook |
| **Find & Import** | `⌘K` / `⌘⇧I` | Global search (Notes & Books) / Import Books (EPUB / PDF) |
| **View Mode** | `⌘1` / `⌘2` / `⌘3` | Switch to **Edit** / **Preview** / **Split** |
| **Formatting** | `⌘B` / `⌘I` | Bold / Italic |
| **PDF Reader** | `⌘-` / `⌘0` / `⌘=` | Zoom out / Fit to width / Zoom in |
| **EPUB Reader** | `←` `→` / `Space` / Trackpad swipe | Turn pages |

---

## Roadmap

- [x] **macOS MVP (M0–M3)**: Three-column Notes, Edit/Preview/Split, CJK full-text search, iCloud Drive sync with Conflict copies, EPUB & PDF readers with synced Reading positions, 30-day Trash
- [x] **Agent-Friendly Phase 1**: Bundled `folio` CLI, official Agent Skill, one-step `folio setup`, Settings copy box, optimistic locking & safety guardrails
- [ ] **v0.2 Reading-to-Notes Bridge**: Highlight & annotate Books → one-click excerpt into a Note with deep links back to the source passage
- [ ] **iPadOS / iOS Apps**: `FolioKit` is already platform-independent; mobile UI planned once an Apple Developer account is enabled

---

## Build from Source

### Tech Stack

`Swift 6` · `SwiftUI` · `TextKit 2` · `swift-cmark (GFM)` · `GRDB (SQLite FTS5)` · `PDFKit` · `WKWebView` · `ZIPFoundation` · `iCloud Drive`

### Prerequisites

- **macOS 15.6+** and **Xcode 26**
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)**: `brew install xcodegen`
- **Free Apple ID is enough** (macOS uses *Sign to Run Locally* with no expiration; iOS will require a paid Apple Developer account later)

### Quick Build

```sh
# 1. Generate the Xcode project (.xcodeproj is gitignored)
xcodegen generate && open Folio.xcodeproj

# 2. Run the Folio scheme in Xcode (⇧⌘R) or archive a Release build
```

<details>
<summary><strong>Tests, CLI dev builds &amp; troubleshooting (click to expand)</strong></summary>

#### Tests & Dev Targets

```sh
# Core FolioKit unit tests (set FOLIO_PERF=1 to include the 10,000-Note benchmarks)
cd Packages/FolioKit && swift test

# folio CLI black-box tests (in Packages/FolioCLI)
cd Packages/FolioCLI && swift test

# Build the CLI standalone from the repo root (.build/debug/folio)
swift build --product folio

# Compile-check the App layer without Xcode (root Package.swift is dev-only)
swift build --product FolioDevApp

# Regenerate the programmatic App icon into Resources/Assets.xcassets
swift scripts/make-icon.swift
```

#### Packaging Notes & Known Workarounds

- **Bundled executable names**: `folio` ships inside `Folio.app/Contents/MacOS/folio`, and the user-facing Skill lives in `Skills/folio/` (bundled into `Contents/Resources/Skills/folio/`). Because default macOS APFS is case-insensitive, `Folio` and `folio` would collide, so the app binary is named `FolioApp` and the CLI Xcode target is `FolioCLIMain` (dev builds of `folio setup` symlink the repo's `Skills/folio`).
- **Missing `_sqlite3_snapshot_*` linker symbols**: When running `swift test` or `swift build` locally, pass the SDK library path:
  ```sh
  LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift test
  ```
- **`swift build` stalls while `.build/build.db` keeps growing** ([#15](https://github.com/cryptowizard0/folio/issues/15)): Fixed; `FolioDevApp` no longer uses the repo root as its target directory. A `.build/` created before the fix still repeats the old scan once, so delete it:
  ```sh
  rm -rf .build
  ```

</details>

---

## Documentation

> Note: Design and engineering docs below are currently written in Chinese.

| Document | Description |
|---|---|
| [docs/MVP.md](docs/MVP.md) | Complete MVP product & architecture specification |
| [docs/perf.md](docs/perf.md) | 10,000-Note performance benchmarks & profiling log |
| [GLOSSARY.md](GLOSSARY.md) | Domain glossary (Vault, Notebook, Note, Book, etc.) |
| [docs/adr/](docs/adr/) | Architecture Decision Records ([0001 User-chosen Vault](docs/adr/0001-vault-is-a-user-chosen-folder.md) · [0002 Bundled CLI & Separate Index](docs/adr/0002-bundled-cli-with-separate-index.md)) |
| [docs/cli-agent-acceptance.md](docs/cli-agent-acceptance.md) | Manual acceptance checklist for the bundled CLI & Agents |
| [Skills/folio/SKILL.md](Skills/folio/SKILL.md) | Official Agent Skill shipped inside `Folio.app` |
