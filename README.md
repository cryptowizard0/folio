# Folio

轻量、快速的 Markdown 笔记本 + 电子书阅读器。MVP 只做 macOS，以后加 iPadOS / iOS。

- **纯 Markdown 文件**：笔记本就是文件夹，笔记就是 `.md` 文件，随时可以用别的编辑器打开
- **编辑 / 预览 / 分栏**：右上角 Tab 一键切换
- **电子书**：EPUB、PDF 阅读，阅读位置跨设备同步
- **iCloud Drive 同步**：Vault 就是你选的一个普通文件夹，没有服务端，也没有账号
- **原生 SwiftUI**：冷启动不到 0.5 秒，空闲内存几十 MB
- **命令行与 AI Agent**：App 内置 `folio` 命令行工具和一套 Agent Skill，Claude Code、Codex、Antigravity 可以安全地搜索、阅读和整理你的笔记

界面参考印象笔记的三栏布局：笔记本 → 笔记列表 → 编辑区。

## 状态

macOS 版 MVP 已完成，「Agent 友好化」第一期（内置 `folio` CLI 与 Skill）已完成。MVP 方案见 [docs/MVP.md](docs/MVP.md)，性能实测见 [docs/perf.md](docs/perf.md)，术语见 [GLOSSARY.md](GLOSSARY.md)，架构决策见 [docs/adr/](docs/adr/)。

## 命令行与 AI Agent

`Folio.app` 自带 `folio` 命令行工具（`Folio.app/Contents/MacOS/folio`）和一套给 AI Agent 用的 Skill，二者与 App 永远同版本。

**一次性配置**：打开 Folio →「设置」→「命令行与 Agent」，复制那条带当前 Vault 路径的命令，在终端运行即可。它等价于：

```sh
/Applications/Folio.app/Contents/MacOS/folio setup --vault '<你的 Vault 路径>'
```

`folio setup` 会：

- 建立 `~/.local/bin/folio` 软链（可用 `--bin-dir` 改位置；目录不在 `PATH` 里时会提示怎么加）
- 为本机已安装的 Agent 建立 Skill 软链：Claude Code（`~/.claude/skills/folio`）、Codex（`~/.agents/skills/folio`）、Antigravity（`~/.gemini/config/skills/folio`）。也可以用 `--skill-dir` 手动指定，或用 `--copy` 复制而不是软链（复制的那份不会随 App 升级）
- 把默认 Vault 写进 `~/.config/folio/config.json`

重复运行是安全的。之后在 Agent 里直接说「帮我搜一下 Folio 里关于 XX 的笔记」「把这段总结存到工作笔记本」「帮我整理一下收件箱」即可。

**常用命令**：

```sh
folio status                               # Vault 概况：各 Notebook 的 Note 数、Book、Trash、iCloud 状态
folio search 周报 --json                    # 搜 Note（标题与正文）和 Book（书名与作者）
folio note list --notebook 工作 --limit 20
folio note get <NoteID> --outline           # 先看大纲，再用 --lines 10:40 按行读
echo "- 新的一条" | folio note edit <NoteID> --append-stdin --if-match <revision>
folio note move <NoteID> --to 归档 --dry-run # 先预演，再去掉 --dry-run 执行
```

要点：

- 每条命令加 `--json` 时 stdout 只输出一份 JSON，错误以 `{"error": {"code", "message", "hint"}}` 输出到 stderr，退出码有固定含义（`folio --help` 里有完整列表）
- 编辑前先用 `folio note get` 拿到 `revision`，编辑时带 `--if-match`；文件在这期间被改过就返回 `revision_mismatch`（退出码 4），不会覆盖
- Folio 不写 front matter：编辑时原样保留文件里已有的 front matter，正文以 front matter 开头会被拒绝
- 删除都进 **Trash**；`folio trash empty` 必须带 `--confirm`
- CLI 有自己的索引（`~/Library/Caches/folio-cli/`），不碰 App 的沙盒数据。全局查询前默认先增量对账；连续查询可以先 `folio sync`，再加 `--no-sync` 提速
- 1 万篇的 Vault 第一次运行要建索引，约十几秒

每个子命令的参数以 `folio <子命令> --help` 为准。设计取舍见 [ADR 0002](docs/adr/0002-bundled-cli-with-separate-index.md)。

## 技术栈

Swift 6 · SwiftUI · TextKit 2 · swift-cmark (GFM) · GRDB (SQLite FTS5) · PDFKit · WKWebView · ZIPFoundation · iCloud Drive

## 开发环境

- macOS 15.6+，Xcode 26
- `brew install xcodegen`
- 免费 Apple ID 即可（Mac 本地签名）；以后做 iOS 版需要付费开发者账号
- 生成工程并编译：`xcodegen generate && open Folio.xcodeproj`（`.xcodeproj` 不进仓库）
- App 图标由 `scripts/make-icon.swift` 用代码绘制，改完运行 `swift scripts/make-icon.swift` 重新生成 `Resources/Assets.xcassets`
- 核心模块测试：`cd Packages/FolioKit && swift test`
- `folio` 命令行工具（代码与黑盒测试在 `Packages/FolioCLI`）：`cd Packages/FolioCLI && swift test`；在仓库根目录 `swift build --product folio` 得到 `.build/debug/folio`
- 本机跑 `swift test` / `swift build` 若链接时报找不到 `_sqlite3_snapshot_*`，加上 `LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib"`
- 仓库根目录下有很大的 `build/` 时，`swift build` 可能卡住不动（[#15](https://github.com/cryptowizard0/folio/issues/15)）；临时办法是把构建产物放到仓库外：`swift build --product folio --scratch-path /tmp/folio-build`
- `folio` 随 App 打包在 `Folio.app/Contents/MacOS/folio`（在不区分大小写的磁盘上 `Folio` 和 `folio` 是同一个名字，所以 App 自己的可执行文件叫 `FolioApp`，CLI 的 Xcode 目标叫 `FolioCLIMain`）；面向用户的 Agent Skill 在 `Skills/folio/`，打包进 `Contents/Resources/Skills/folio/`。`folio setup` 建立 PATH 软链和各 Agent 的 Skill 软链（开发构建链接仓库里的 `Skills/folio`）。手动验收清单见 [docs/cli-agent-acceptance.md](docs/cli-agent-acceptance.md)
- 没有 Xcode 时只检查 App 层能否编译：在仓库根目录 `swift build --product FolioDevApp`（根目录的 `Package.swift` 仅供开发检查用）
