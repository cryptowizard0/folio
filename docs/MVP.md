# Folio MVP 方案

> 轻量、快速的 Markdown 笔记本 + 电子书阅读器。只做苹果全家（macOS / iPadOS / iOS），数据是 iCloud Drive 里的纯 `.md` 文件，自用。

---

## 1. 目标与边界

### MVP 要做的

| 模块 | 内容 |
|---|---|
| 笔记本 | 文件夹即笔记本，支持嵌套；新建、重命名、删除（进废纸篓） |
| 笔记 | `.md` 文件；新建、重命名、移动、删除；按修改时间排序；置顶 |
| 编辑 | 源码编辑 + 轻量语法高亮；自动保存；粘贴/拖入图片存入 `assets/` |
| 预览 | GFM 渲染（表格、任务列表、删除线、代码高亮） |
| 模式切换 | 右上角 Tab：**编辑 / 预览 / 分栏**（iPhone 无分栏） |
| 搜索 | 标题 + 全文，中文可搜 |
| 电子书 | PDF、EPUB 阅读；书架；阅读进度跨设备同步 |
| 同步 | iCloud Drive（App 自己的 ubiquity container） |
| 平台 | macOS 15+、iOS 18+、iPadOS 18+，一套 SwiftUI 代码 |

### MVP 不做的（v0.2 以后）

- 电子书高亮 / 批注 → 一键摘录到笔记（产品亮点，但放在 MVP 之后）
- 标签管理视图、笔记间双链
- 数学公式（KaTeX）、Mermaid 图
- 导出 PDF / HTML、分享
- 所见即所得编辑
- MOBI / AZW3 / TXT

### 性能指标（验收标准）

| 指标 | 目标 |
|---|---|
| 冷启动到可编辑 | Mac ≤ 500ms，iPhone ≤ 800ms |
| 切换笔记 | ≤ 50ms |
| 1 万篇笔记全文搜索 | ≤ 100ms |
| 空闲内存 | Mac ≤ 80MB，iPhone ≤ 50MB |
| 安装包 | ≤ 15MB |

---

## 2. 技术选型

| 层 | 选型 | 理由 |
|---|---|---|
| 语言 / UI | **Swift 6 + SwiftUI**，必要处桥接 AppKit / UIKit | 原生最快最省；一套代码三端 |
| 最低系统 | macOS 15 / iOS 18 | 开发机是 macOS 15.6；自用无需兼容老系统 |
| 工程生成 | **XcodeGen**（`project.yml`） | 不提交 `.xcodeproj`，避免 pbxproj 冲突，配置可读 |
| 编辑器 | `NSTextView` / `UITextView`（**TextKit 2**）+ 自研增量高亮 | SwiftUI `TextEditor` 控制力不够；只重算被编辑的段落，大文件也跟手 |
| Markdown 解析 | **apple/swift-cmark**（`gfm` 分支）→ HTML | C 实现，极快；GFM 扩展齐全；Apple 维护 |
| 预览 | 单个常驻 `WKWebView` + 本地 `preview.html` / CSS / highlight.js | 启动时预热，切换笔记只调 JS 替换 `innerHTML`，不重新加载页面 |
| 索引 / 搜索 | **GRDB.swift** + SQLite **FTS5 `trigram` 分词器** | trigram 原生支持中文子串匹配，无需分词库；1–2 字查询回退 `LIKE` |
| 文件同步 | iCloud ubiquity container + `NSFileCoordinator` + `NSMetadataQuery` | 系统级同步，零服务端 |
| 小型偏好同步 | `NSUbiquitousKeyValueStore` | 主题、上次打开的笔记等 |
| PDF | **PDFKit**（`PDFView`） | 系统自带，零依赖 |
| EPUB | 自研轻量阅读器：**ZIPFoundation** 解压 + OPF 解析 + `WKWebView` CSS 分栏分页 | Readium 太重；MVP 只需翻页、目录、进度 |
| Front matter | 手写极简 YAML 解析（仅平铺键值和字符串数组） | 少一个依赖 |

**第三方依赖总共 3 个**：swift-cmark、GRDB.swift、ZIPFoundation（外加打包进资源的 highlight.js）。

### 不选的方案

- **Electron / Tauri**：资源占用高，或 iOS 和 iCloud 支持不成熟。
- **CloudKit + SwiftData**：数据被锁进 App，违背"纯 md 文件"的原则。
- **Readium Swift Toolkit**：功能全但体积和复杂度远超 MVP 需要，等有 CFI 级高亮需求再评估。

---

## 3. 数据设计

### 3.1 iCloud 目录结构

```
iCloud Drive/Folio/                     ← ubiquity container 的 Documents/
├── Notebooks/
│   ├── 工作/
│   │   ├── 周报 2026-W49.md
│   │   └── assets/
│   │       └── 20261204-153012.png
│   └── 读书笔记/
│       └── 2026/
│           └── 人类简史 摘录.md
├── Books/
│   ├── 人类简史.epub
│   └── SICP.pdf
├── .folio/
│   └── books/
│       └── <bookId>.json               ← 每本书一个状态文件：进度、最后阅读时间
└── .Trash/                             ← App 内废纸篓，30 天后清理
```

- **笔记本 = 文件夹**，**笔记标题 = 文件名**（去掉 `.md`），改标题即重命名文件。
- **每本书一个状态文件**，而不是一个大的 `books.json`，这样两台设备同时读不同的书不会互相冲突。
- `bookId` = 文件大小 + 前 1MB 内容的 SHA-256，跨设备稳定，书改名也不丢进度。

### 3.2 笔记格式

```markdown
---
id: 3F2A9C1E-6B7D-4E0A-9C55-1A2B3C4D5E6F
created: 2026-12-04T15:30:12+08:00
tags: [读书, 历史]
pinned: false
---

正文……
```

- Front matter 全部**可选**。外部工具新建的、没有 front matter 的 `.md` 也能正常识别。
- App 新建笔记时写入 `id` 和 `created`。`id` 用于以后的笔记链接，改名不影响。
- 修改时间直接取文件的 mtime，不写进文件，避免每次保存都改动头部。

### 3.3 本地索引（不同步，每台设备自己建）

位置：`Application Support/Folio/index.sqlite`

```sql
CREATE TABLE note (
  path       TEXT PRIMARY KEY,   -- 相对 Notebooks/ 的路径
  id         TEXT,
  notebook   TEXT NOT NULL,      -- 所在文件夹的相对路径
  title      TEXT NOT NULL,
  snippet    TEXT,               -- 正文前 120 字，用于列表
  created    REAL,
  modified   REAL NOT NULL,
  pinned     INTEGER DEFAULT 0,
  tags       TEXT,               -- JSON 数组
  downloaded INTEGER DEFAULT 1   -- iOS 上是否已下载正文
);
CREATE INDEX note_notebook_modified ON note(notebook, pinned DESC, modified DESC);

CREATE VIRTUAL TABLE note_fts USING fts5(
  path UNINDEXED, title, body, tokenize='trigram'
);

CREATE TABLE book (
  id       TEXT PRIMARY KEY,
  path     TEXT NOT NULL,
  title    TEXT, author TEXT,
  format   TEXT NOT NULL,        -- 'pdf' | 'epub'
  cover    TEXT,                 -- 本地缓存的封面路径
  added    REAL
);
```

- **列表、搜索、排序只查索引**，不读文件。
- 启动时先用旧索引立刻出界面，后台再对比文件系统（mtime）做增量修正。
- 索引坏了直接删库重建，数据永远以文件为准。

---

## 4. 架构

### 4.1 工程结构

```
folio/
├── project.yml                 ← XcodeGen 配置
├── App/
│   ├── FolioApp.swift
│   ├── Shared/                 ← 三栏布局、侧边栏、笔记列表、工具栏 Tab
│   ├── macOS/                  ← 菜单、快捷键、窗口
│   └── iOS/                    ← 导航栈、键盘工具条
├── Packages/FolioKit/          ← 本地 Swift Package，便于单测
│   ├── Sources/
│   │   ├── FolioCore/          ← Vault（文件读写）、Index（GRDB）、Sync（MetadataQuery）、FrontMatter
│   │   ├── FolioEditor/        ← MarkdownTextView、Highlighter、Renderer、PreviewView
│   │   └── FolioReader/        ← PDFReaderView、EPUBBook、EPUBReaderView、Bookshelf
│   └── Tests/
├── Resources/Preview/          ← preview.html、style.css、highlight.min.js
└── docs/
```

### 4.2 模块职责

```
┌──────────────── SwiftUI 视图层 ────────────────┐
│ Sidebar │ NoteList │ EditorContainer │ Reader   │
└────┬────────┬───────────┬──────────────┬───────┘
     │        │           │              │
     ▼        ▼           ▼              ▼
  ┌─────────────── AppStore（@Observable）──────────┐
  │ 当前笔记本 / 当前笔记 / 编辑模式 / 搜索词        │
  └────┬──────────────┬─────────────────┬──────────┘
       ▼              ▼                 ▼
   ┌────────┐   ┌──────────┐     ┌────────────┐
   │ Vault  │◀─▶│  Index   │     │ SyncWatcher│
   │文件读写│   │GRDB+FTS5 │◀────│MetadataQuery│
   └────────┘   └──────────┘     └────────────┘
        ▲                               │
        └──── NSFileCoordinator ────────┘
```

- **Vault**：唯一读写文件的地方。所有写操作经过 `NSFileCoordinator`，原子写入。
- **Index**：监听 Vault 和 SyncWatcher 的变更事件，增量更新。
- **SyncWatcher**：`NSMetadataQuery` 监听 ubiquity container，处理其他设备的改动、下载状态和冲突。
- **AppStore**：`@Observable` 全局状态，视图只读它。

### 4.3 关键流程

**保存**
1. 用户输入 → 停顿 1 秒后防抖保存；切换笔记、App 进后台、窗口失焦时立即保存。
2. Vault 协调写入 → 发出 `noteChanged` → Index 更新这一条。

**外部改动（其他设备同步过来）**
1. SyncWatcher 收到变化。
2. 这篇笔记**没有**未保存的本地修改 → 静默重新加载。
3. **有**未保存修改 → 保留本地版本，把远端版本另存为 `标题 (冲突 2026-12-04 15-30).md`。

**iCloud 冲突**（`NSFileVersion` 的 unresolved conflicts）
- 处理方式同上：当前版本保留，其他版本另存为冲突副本，然后标记为已解决。自用场景下极少发生，宁可多一个文件，也不丢内容。

**iOS 按需下载**
- 笔记（小文件）：首次启动时全部请求下载（`startDownloadingUbiquitousItem`），保证搜索完整。
- 书（大文件）：只在打开时下载，书架上显示云朵图标和下载进度。

### 4.4 编辑器细节

- **高亮**：`NSTextStorageDelegate` 只重新着色被编辑的段落，范围扩展到所在的代码块边界。规则是按行的状态机：标题、列表、引用、代码围栏、行内代码、粗体 / 斜体、链接。不建 AST。
- **字体**：正文用系统字体，代码用 SF Mono。标题只加粗、不放大，避免排版跳动。
- **图片**：粘贴或拖入时，复制到当前笔记本的 `assets/`，文件名用时间戳，插入 `![](assets/xxx.png)`。
- **快捷键**（Mac）：⌘1 编辑、⌘2 预览、⌘3 分栏、⌘N 新建笔记、⌘⇧N 新建笔记本、⌘K 搜索、⌘B / ⌘I 粗体 / 斜体。

### 4.5 预览细节

- 启动时创建**一个** `WKWebView` 加载 `preview.html`，常驻不销毁。
- 渲染：后台线程用 cmark-gfm 把 Markdown 转成 HTML → 调用 JS `render(html)` 替换内容，然后 highlight.js 只高亮新的代码块。
- 相对路径图片（`assets/…`）通过 `WKURLSchemeHandler`（`folio-asset://`）提供，不需要放宽文件访问权限。
- 分栏模式：编辑时 300ms 防抖刷新预览，并按标题锚点同步滚动位置。

### 4.6 电子书细节

**PDF**：`PDFView` 包一层 Representable；进度 = 页码；支持目录（`PDFOutline`）、缩放、单页 / 连续滚动。

**EPUB**：
1. ZIPFoundation 解压到 `Caches/epub/<bookId>/`（缓存，可删）。
2. 解析 `META-INF/container.xml` → OPF → 得到 spine（章节顺序）、manifest、元数据、封面。目录读 `nav.xhtml`（EPUB3）或 `toc.ncx`（EPUB2）。
3. `WKWebView` 加载章节 XHTML，注入 CSS 多栏布局实现左右翻页，并支持字号、行距、主题（白 / 米黄 / 深色）。
4. 资源（图片、CSS、字体）通过 `WKURLSchemeHandler`（`folio-epub://`）从解压目录提供。
5. 进度 = `{spineIndex, progression(0–1)}`。MVP 不做 CFI，够用于"上次读到哪"。

**进度同步**：翻页后 2 秒防抖写入 `.folio/books/<bookId>.json`；打开书时读取。

---

## 5. 界面

### Mac / iPad：三栏 `NavigationSplitView`

```
┌──────────┬────────────┬─────────────────────────────────┐
│ 笔记本   │ 笔记列表   │ 面包屑          [编辑|预览|分栏]│
│  工作    │ ┌────────┐ │                                 │
│  读书笔记│ │标题    │ │  编辑区 / 预览区                │
│   └2026  │ │摘要…   │ │                                 │
│ 书架     │ │时间    │ │                                 │
│  正在读  │ └────────┘ │                                 │
│  全部书籍│            │                                 │
│ 废纸篓   │            │                                 │
└──────────┴────────────┴─────────────────────────────────┘
```

- 打开书时，第二、三栏合并为阅读区（书架 → 网格封面 → 阅读器）。
- 模式 Tab：工具栏 `.primaryAction` 位置放分段 `Picker`，每篇笔记记住自己的模式。

### iPhone：导航栈

笔记本列表 → 笔记列表 → 编辑器（右上角 **编辑 / 预览** 两段切换）。底部 Tab：**笔记 / 书架 / 搜索**。

---

## 6. 里程碑

| 阶段 | 内容 | 完成标准 |
|---|---|---|
| **M0 骨架** | XcodeGen 工程、三个模块、GitHub Actions 编译 + 单测 | `xcodegen && xcodebuild` 在 Mac 和 iOS 模拟器上通过 |
| **M1 Mac 笔记** | Vault、Index、三栏 UI、编辑器高亮、预览、模式 Tab、搜索、图片粘贴；先用本地文件夹 | 日常记笔记可用；满足性能指标 |
| **M2 iCloud + iOS** | 切到 ubiquity container、SyncWatcher、冲突处理、iPhone / iPad 布局 | Mac 改一篇，iPhone 10 秒内看到；断网编辑再联网不丢数据 |
| **M3 电子书** | 书架、PDF 阅读器、EPUB 阅读器、进度同步 | Mac 读到第 N 页，iPhone 打开同一本书从第 N 页开始 |

**MVP = M0 到 M3。** 之后的 v0.2 首推：电子书高亮 → 摘录到笔记，并能从笔记跳回原文。

---

## 7. 前置条件

- **安装 Xcode**（Xcode 26 需要 macOS 15.6 及以上，本机满足），装完后执行 `sudo xcode-select -s /Applications/Xcode.app`。
- **安装 XcodeGen**：`brew install xcodegen`。
- **Apple Developer 账号（99 美元/年）**：iCloud container 权限只有付费账号才能开。没有的话 M1 可以照常做（本地文件夹），M2 之前需要准备好。
  - 没有付费账号的退路：Mac 端直接读写 `~/Library/Mobile Documents/com~apple~CloudDocs/Folio`（关闭沙盒），iOS 端用文件夹选择器授权 iCloud Drive 里的同一个文件夹，保存 security-scoped bookmark。能用，但下载状态和协调写入更麻烦，不推荐。
- **装到自己的 iPhone**：付费账号的开发签名直接装，有效期一年；或者走 TestFlight 内部测试（每个构建 90 天）。免费账号的签名 7 天就过期，而且开不了 iCloud。

---

## 8. 风险

| 风险 | 应对 |
|---|---|
| iCloud 同步延迟不可控（有时几十秒） | 界面显示同步状态；保存与同步解耦，绝不阻塞编辑 |
| FTS5 trigram 搜 1–2 个汉字无效 | 短查询回退到 `LIKE '%x%'`，在 1 万篇规模下仍是毫秒级 |
| EPUB 排版千奇百怪 | 注入的 CSS 只控制分栏和主题，尽量不覆盖书本身的样式；问题书单独记录 |
| TextKit 2 在超大文件（>1MB）上的表现 | 超过阈值时关闭高亮，退化为纯文本 |
| 外部编辑器同时修改同一文件 | 依赖 `NSFileCoordinator` 和 presenter 回调，按"外部改动"流程处理 |
