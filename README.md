# Folio

轻量、快速的 Markdown 笔记本 + 电子书阅读器。MVP 只做 macOS，以后加 iPadOS / iOS。

- **纯 Markdown 文件**：笔记本就是文件夹，笔记就是 `.md` 文件，随时可以用别的编辑器打开
- **编辑 / 预览 / 分栏**：右上角 Tab 一键切换
- **电子书**：EPUB、PDF 阅读，进度跨设备同步
- **iCloud Drive 同步**：Vault 就是你选的一个普通文件夹，没有服务端，也没有账号
- **原生 SwiftUI**：冷启动不到 0.5 秒，空闲内存几十 MB

界面参考印象笔记的三栏布局：笔记本 → 笔记列表 → 编辑区。

## 状态

设计阶段。MVP 方案见 [docs/MVP.md](docs/MVP.md)，术语见 [GLOSSARY.md](GLOSSARY.md)，架构决策见 [docs/adr/](docs/adr/)。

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
- `folio` 随 App 打包在 `Folio.app/Contents/MacOS/folio`（在不区分大小写的磁盘上 `Folio` 和 `folio` 是同一个名字，所以 App 自己的可执行文件叫 `FolioApp`，CLI 的 Xcode 目标叫 `FolioCLIMain`）；面向用户的 Agent Skill 在 `Skills/folio/`，打包进 `Contents/Resources/Skills/folio/`。`folio setup` 建立 PATH 软链和各 Agent 的 Skill 软链（开发构建链接仓库里的 `Skills/folio`）。手动验收清单见 [docs/cli-agent-acceptance.md](docs/cli-agent-acceptance.md)
- 没有 Xcode 时只检查 App 层能否编译：在仓库根目录 `swift build --product FolioDevApp`（根目录的 `Package.swift` 仅供开发检查用）
