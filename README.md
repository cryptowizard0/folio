# Folio

轻量、快速的 Markdown 笔记本 + 电子书阅读器，面向 macOS / iPadOS / iOS。

- **纯 Markdown 文件**：笔记本就是文件夹，笔记就是 `.md` 文件，随时可以用别的编辑器打开
- **编辑 / 预览 / 分栏**：右上角 Tab 一键切换
- **电子书**：EPUB、PDF 阅读，进度跨设备同步
- **iCloud 同步**：没有服务端，没有账号
- **原生 SwiftUI**：冷启动不到 0.5 秒，空闲内存几十 MB

界面参考印象笔记的三栏布局：笔记本 → 笔记列表 → 编辑区。

## 状态

设计阶段。MVP 方案见 [docs/MVP.md](docs/MVP.md)。

## 技术栈

Swift 6 · SwiftUI · TextKit 2 · swift-cmark (GFM) · GRDB (SQLite FTS5) · PDFKit · WKWebView · ZIPFoundation · iCloud Drive

## 开发环境

- macOS 15.6+，Xcode 26
- `brew install xcodegen`
- iCloud 同步需要 Apple Developer 付费账号
