# Folio MVP 方案

> 轻量、快速的 Markdown 笔记本 + 电子书阅读器，自用。数据是用户自选文件夹里的纯 `.md` 文件，经 iCloud Drive 同步。MVP 只做 Mac；代码按 macOS / iPadOS / iOS 三端共用来写。

- 术语以 [GLOSSARY.md](../GLOSSARY.md) 为准，本文的 **Vault**、**Notebook**、**Note**、**Book** 等都按那里的定义使用。
- 架构决策记录在 [docs/adr/](adr/)。

---

## 1. 目标与边界

### MVP 要做的（仅 Mac）

| 模块 | 内容 |
|---|---|
| Vault | 首次启动选择一个文件夹作为 Vault（默认建议 `iCloud Drive/Folio`）；同一时间只打开一个，可在设置中更换 |
| Notebook | 只有一层；新建、改名、删除（进 Trash）；按名称排序（中文按拼音），**Inbox** 固定在最前 |
| Note | 新建、改标题、移动、删除（进 Trash）、置顶；列表按「置顶 → 修改时间」或「置顶 → 标题」排序 |
| 编辑 | 源码编辑 + 轻量语法高亮；自动保存；粘贴/拖入图片存为 **Attachment** |
| 预览 | 标准 GFM 渲染（表格、任务列表、删除线、代码高亮） |
| View mode | 右上角 Tab：**编辑 / 预览 / 分栏** |
| 搜索 | Note 标题 + 正文全文（中文可搜）；Book 书名 + 作者；结果分两组 |
| 电子书 | PDF、EPUB（只做左右翻页）；Bookshelf；**Currently reading**；手动标 **Finished**；**Reading position** 跨设备同步 |
| Trash | Note、Notebook、Book 删除后进 Trash，30 天后自动清除，可恢复到原位置，可一键清空 |
| 外观 | 跟随系统浅色 / 深色；编辑器、预览各一个字号设置；电子书三种阅读主题（白 / 米黄 / 深色） |

### MVP 不做的

- **iPhone / iPad 版**：等开通 Apple Developer 付费账号后再做（免费签名 7 天过期，没法日常用）。核心模块从第一天起就不依赖 AppKit，界面层以后补。
- 电子书高亮 / 批注 → 一键摘录到 Note，并能跳回原文（v0.2 首推）
- 标签界面（front matter 里的 `tags` 只读入、暂不展示）、Note 间链接
- Obsidian 特有语法：`[[双链]]`、`![[嵌入]]`、`> [!note]` callout。预览中按普通文本显示，不改文件
- 数学公式（KaTeX）、Mermaid 图
- 导出 PDF / HTML、分享
- 所见即所得编辑
- EPUB 上下滚动模式；Book 正文全文搜索
- MOBI / AZW3 / TXT
- 多个 Vault 同时打开、自定义主题和 CSS、Notebook 手动拖动排序
- 清理没有被任何 Note 引用的 Attachment

### 性能指标（验收标准，Mac）

| 指标 | 目标 |
|---|---|
| 冷启动到可编辑 | ≤ 500ms |
| 切换 Note | ≤ 50ms |
| 1 万篇 Note 全文搜索 | ≤ 100ms |
| 空闲内存 | ≤ 80MB |
| 安装包 | ≤ 15MB |

---

## 2. 技术选型

| 层 | 选型 | 理由 |
|---|---|---|
| 语言 / UI | **Swift 6 + SwiftUI**，必要处桥接 AppKit（以后加 UIKit） | 原生最快最省；以后三端共用 |
| 最低系统 | macOS 15（以后 iOS / iPadOS 18） | 开发机是 macOS 15.6；自用无需兼容老系统 |
| 工程生成 | **XcodeGen**（`project.yml`） | 不提交 `.xcodeproj`，避免 pbxproj 冲突，配置可读 |
| 签名 | 免费账号「Sign to Run Locally」，开启 App Sandbox + 用户所选文件读写权限 | Mac 上本地运行不过期，不需要付费账号 |
| Vault 访问 | 文件夹选择器 + **security-scoped bookmark** | 见 [ADR 0001](adr/0001-vault-is-a-user-chosen-folder.md) |
| 同步 | 系统的 iCloud Drive，App 不含同步逻辑 | 不需要付费账号；Vault 在 Finder 中可见 |
| 文件变化检测 | `NSFilePresenter` + 启动 / 回到前台时比对修改时间 | `NSMetadataQuery` 对非 App 容器的文件夹无效 |
| 文件读写 | `NSFileCoordinator`，原子写入 | 与 iCloud 守护进程、其他编辑器正确协调 |
| 编辑器 | `NSTextView`（**TextKit 2**）+ 自研增量高亮 | SwiftUI `TextEditor` 控制力不够；只重算被编辑的段落 |
| Markdown 解析 | **apple/swift-cmark**（`gfm` 分支）→ HTML | C 实现，极快；GFM 扩展齐全；Apple 维护 |
| 预览 | 单个常驻 `WKWebView` + 本地 `preview.html` / CSS / highlight.js | 启动时预热，切换 Note 只调 JS 替换内容 |
| 索引 / 搜索 | **GRDB.swift** + SQLite **FTS5 `trigram` 分词器** | trigram 原生支持中文子串匹配；1–2 字查询回退 `LIKE` |
| PDF | **PDFKit**（`PDFView`） | 系统自带，零依赖 |
| EPUB | 自研轻量阅读器：**ZIPFoundation** 解压 + OPF 解析 + `WKWebView` CSS 分栏分页 | Readium 太重；MVP 只需翻页、目录、阅读位置 |
| Front matter | 手写极简 YAML 读取（平铺键值和字符串数组），**只读不写** | 少一个依赖；Folio 不往 Note 里写任何元数据 |
| 本机偏好 | `UserDefaults` | View mode、列表排序方式、字号等，不跨设备 |

**第三方依赖总共 3 个**：swift-cmark、GRDB.swift、ZIPFoundation（外加打包进资源的 highlight.js）。

### 不选的方案

- **App 专属 iCloud 容器 + `NSMetadataQuery` + `NSUbiquitousKeyValueStore`**：需要付费账号，详见 [ADR 0001](adr/0001-vault-is-a-user-chosen-folder.md)。
- **Electron / Tauri**：资源占用高，或 iOS 支持不成熟。
- **CloudKit + SwiftData**：数据被锁进 App，违背纯 `.md` 文件的原则。
- **Readium Swift Toolkit**：功能全但远超 MVP 需要，等有精确到字符的高亮需求再评估。

---

## 3. 数据设计

### 3.1 Vault 目录结构

```
iCloud Drive/Folio/                     ← 用户选定的 Vault
├── Notebooks/
│   ├── 收件箱/                          ← Inbox，自动创建，不能删除或改名
│   ├── 工作/
│   │   └── 周报 2026-W49.md
│   ├── 读书笔记/
│   │   ├── 人类简史 摘录.md
│   │   └── 2026/                       ← 外部工具建的子文件夹：其中的 Note 归入「读书笔记」
│   │       └── 年度书单.md
│   └── 散落的笔记.md                    ← 不在任何 Notebook 里：只出现在 All notes
├── Attachments/
│   └── 20261204-153012-a1b2.png
├── Books/
│   ├── 人类简史.epub
│   └── SICP.pdf
├── .folio/
│   ├── pins.json                       ← 置顶的 Note 路径列表
│   └── books/
│       └── <bookId>.json               ← 每本 Book 一个：阅读位置、最后阅读时间、是否读完
└── .Trash/
    ├── manifest.json                   ← 每个条目的原路径和删除时间
    └── <删除时间>-<原名>/                ← 被删除的 Note / Notebook / Book
```

**Notebook 与 Note**
- Notebook = `Notebooks/` 下的一级文件夹。Folio 自己永远不建子文件夹；外部工具建的子文件夹里的 Note 视为属于上一层 Notebook，照常显示和编辑。
- 直接放在 `Notebooks/` 根目录的 `.md` 只出现在 **All notes**。在 All notes 中新建的 Note 放进 Inbox。
- Inbox 在外部被删除或改名后，下次需要时自动重建一个空的。

**Title 与文件名**
- Note 的 Title = 文件名去掉 `.md`。编辑区正文上方有独立的标题框，正文里的 `# 标题` 不做特殊处理。
- 标题里的文件名非法字符（`/`、`:`、`\` 等）替换成 `-`。
- 同一 Notebook 里重名时自动加后缀：「周报 2」「周报 3」。新建、改名、移动都按这条规则处理，不弹窗询问。
- 新建时还没起名的文件名为「无标题 2026-12-04 15.30」。
- 标题框失去焦点或按回车时才重命名文件，打字过程中不改。

**Attachment**
- 粘贴或拖入的图片复制到 `Attachments/`，文件名 = 时间戳 + 4 位随机串。
- 插入的链接按 Note 所在位置计算相对路径。Folio 管理的 Note 都在 `Notebooks/<Notebook>/` 下，深度相同，所以链接总是 `../../Attachments/xxx.png`，在 Notebook 之间移动 Note 时链接不会断。
- 删除 Note 时不删除它引用的 Attachment。

**不写 front matter**
- Folio 不往 Note 里写任何元数据。已有的 front matter（Obsidian 等工具写的）原样保留；`tags` 读入索引，MVP 暂不展示。
- 不记录创建时间；修改时间直接取文件的修改时间。
- 置顶状态存在 `.folio/pins.json`（Vault 内相对路径列表），随 iCloud 同步。在 Folio 里改名或移动时同步更新这个文件；在外部改名的 Note 会失去置顶，这可以接受。置顶不改动 Note 文件，所以不改变修改时间。

**Book**
- 导入 = 复制进 `Books/`，平铺不分文件夹，原文件不动。
- `bookId` = 文件大小 + 前 1MB 内容的 SHA-256，跨设备稳定，改名也不丢阅读位置。导入时如果 `bookId` 已存在，提示「已在书架」，不再复制。
- 每本 Book 一个状态文件，而不是一个大文件，这样两台设备同时读不同的书不会冲突：

```json
{ "position": { "spine": 7, "progression": 0.42 }, "lastRead": "2026-12-04T15:30:12+08:00", "finished": false }
```

  PDF 的 `position` 是 `{ "page": 128 }`。

**Trash**
- 删除 Note、Notebook（连同里面所有 Note）、Book 时，把它们移进 `.Trash/`，并在 `manifest.json` 里记下原路径和删除时间。
- 恢复时回到原路径；原来的 Notebook 已经不在了就重建；原路径被占用时按重名规则加后缀。
- 删除超过 30 天的条目在启动时自动清除。Trash 视图里可以一键清空。
- 在外部工具里直接删除的文件不进 Trash。

### 3.2 本地索引（不同步，每台设备自己建）

位置：`Application Support/Folio/index.sqlite`

```sql
CREATE TABLE note (
  path      TEXT PRIMARY KEY,   -- Vault 内相对路径
  notebook  TEXT,               -- 所属 Notebook 名；不在任何 Notebook 里时为 NULL
  title     TEXT NOT NULL,
  snippet   TEXT,               -- 正文前 120 字，用于列表
  modified  REAL NOT NULL,
  tags      TEXT                -- JSON 数组，来自已有 front matter
);
CREATE INDEX note_notebook_modified ON note(notebook, modified DESC);

CREATE VIRTUAL TABLE note_fts USING fts5(
  path UNINDEXED, title, body, tokenize='trigram'
);

CREATE TABLE book (
  id        TEXT PRIMARY KEY,   -- bookId
  path      TEXT NOT NULL,
  title     TEXT, author TEXT,
  format    TEXT NOT NULL,      -- 'pdf' | 'epub'
  cover     TEXT,               -- 本机缓存的封面路径
  last_read REAL,               -- 来自 .folio/books/<bookId>.json
  finished  INTEGER DEFAULT 0
);
```

- 置顶不进索引，启动时读 `pins.json` 放在内存里，排序时合并。
- **列表、搜索、排序只查索引**，不读文件。
- 启动时先用旧索引立刻出界面，后台再对比文件修改时间做增量修正。
- 索引坏了直接删库重建，数据永远以文件为准。

---

## 4. 架构

### 4.1 工程结构

```
folio/
├── project.yml                 ← XcodeGen 配置（MVP 只有 macOS target）
├── App/
│   ├── FolioApp.swift
│   ├── Shared/                 ← 三栏布局、侧边栏、Note 列表、工具栏 Tab（以后 iOS 复用）
│   └── macOS/                  ← 菜单、快捷键、窗口、Vault 选择
├── Packages/FolioKit/          ← 本地 Swift Package，便于单测；不依赖 AppKit / UIKit
│   ├── Sources/
│   │   ├── FolioCore/          ← Vault、Index、VaultWatcher、Trash、Pins、FrontMatter
│   │   ├── FolioEditor/        ← Highlighter、Renderer（平台无关部分）
│   │   └── FolioReader/        ← EPUBBook（解析）、BookState、Bookshelf 模型
│   └── Tests/
├── Resources/Preview/          ← preview.html、style.css、highlight.min.js
└── docs/
```

需要 AppKit 的视图（`NSTextView` 编辑器、`PDFView`、`WKWebView` 包装）放在 `App/macOS/`，以后为 iOS 写对应的 UIKit 版本。

### 4.2 模块职责

```
┌──────────────── SwiftUI 视图层 ────────────────┐
│ Sidebar │ NoteList │ EditorContainer │ Reader   │
└────┬────────┬───────────┬──────────────┬───────┘
     ▼        ▼           ▼              ▼
  ┌─────────────── AppStore（@Observable）──────────┐
  │ 当前 Notebook / 当前 Note / View mode / 搜索词   │
  └────┬──────────────┬─────────────────┬──────────┘
       ▼              ▼                 ▼
   ┌────────┐   ┌──────────┐     ┌──────────────┐
   │ Vault  │◀─▶│  Index   │◀────│ VaultWatcher │
   │文件读写│   │GRDB+FTS5 │     │FilePresenter │
   └────────┘   └──────────┘     └──────────────┘
        ▲                               │
        └──── NSFileCoordinator ────────┘
```

- **Vault**：唯一读写文件的地方，包括 Trash、Pins 和 Book 状态文件。所有写操作经过 `NSFileCoordinator`，原子写入。
- **Index**：监听 Vault 和 VaultWatcher 的变更事件，增量更新。
- **VaultWatcher**：`NSFilePresenter` 监听整个 Vault，发现 iCloud 同步来的改动和其他编辑器的改动；启动和回到前台时补一次修改时间比对，防止漏掉事件。
- **AppStore**：`@Observable` 全局状态，视图只读它。

### 4.3 关键流程

**保存**
1. 用户输入 → 停顿 1 秒后防抖保存；切换 Note、App 进后台、窗口失焦时立即保存。
2. Vault 协调写入 → 发出 `noteChanged` → Index 更新这一条。

**外部改动（iCloud 同步来的，或其他编辑器改的）**
1. VaultWatcher 收到变化。
2. 这篇 Note **没有**未保存的本地修改 → 静默重新加载。
3. **有**未保存修改 → 保留本地版本，把外部版本另存为 **Conflict copy**：`标题 (冲突 2026-12-04 15.30).md`，放在同一个 Notebook。

**iCloud 冲突**（`NSFileVersion` 的 unresolved conflicts，对 iCloud Drive 里的普通文件同样有效）
- 当前版本保留，其他版本各存成一个 Conflict copy，然后标记为已解决。宁可多一个文件，也不丢内容。

**未下载的文件**
- iCloud Drive 可能只保留占位文件。打开 Note 或 Book 时如果还没下载，调用 `startDownloadingUbiquitousItem` 并显示下载中；Note 首次建索引时会主动请求下载全部 `.md`，Book 只在打开时下载。

### 4.4 编辑器细节

- **标题框**：正文上方独立的单行输入框，规则见 3.1。
- **高亮**：`NSTextStorageDelegate` 只重新着色被编辑的段落，范围扩展到所在的代码块边界。规则是按行的状态机：标题、列表、引用、代码围栏、行内代码、粗体 / 斜体、链接。不建 AST。
- **字体**：正文用系统字体，代码用 SF Mono，字号可调。标题只加粗、不放大，避免排版跳动。
- **图片**：粘贴或拖入时存为 Attachment，插入 `![](../../Attachments/xxx.png)`。
- **快捷键**：⌘1 编辑、⌘2 预览、⌘3 分栏、⌘N 新建 Note、⌘⇧N 新建 Notebook、⌘K 搜索、⌘B / ⌘I 粗体 / 斜体。

### 4.5 预览细节

- 启动时创建**一个** `WKWebView` 加载 `preview.html`，常驻不销毁。
- 渲染：后台线程用 cmark-gfm 把 Markdown 转成 HTML → 调用 JS `render(html)` 替换内容，然后 highlight.js 只高亮新的代码块。
- 本地图片通过 `WKURLSchemeHandler`（`folio-file://`）按 Note 所在目录解析相对路径后提供，不需要放宽文件访问权限。
- 分栏模式：编辑时 300ms 防抖刷新预览，并按标题锚点同步滚动位置。
- Obsidian 特有语法不处理，按普通文本显示。

### 4.6 View mode

- 新建的 Note 总是进入**编辑**模式。
- 打开已有的 Note 时，沿用本机上次用的模式（存在 `UserDefaults`），不按每篇 Note 分别记录。

### 4.7 电子书细节

**PDF**：`PDFView` 包一层 Representable；Reading position = 页码；支持目录（`PDFOutline`）、缩放、单页 / 连续滚动。

**EPUB**（只做左右翻页）：
1. ZIPFoundation 解压到 `Caches/epub/<bookId>/`（缓存，可删）。
2. 解析 `META-INF/container.xml` → OPF → 得到 spine（章节顺序）、manifest、元数据、封面。目录读 `nav.xhtml`（EPUB3）或 `toc.ncx`（EPUB2）。
3. `WKWebView` 加载章节 XHTML，注入 CSS 多栏布局实现左右翻页，支持字号、行距和三种阅读主题。方向键、触控板翻页。
4. 资源（图片、CSS、字体）通过 `WKURLSchemeHandler`（`folio-epub://`）从解压目录提供。
5. Reading position = `{spine, progression(0–1)}`。以后加滚动模式也不用改这个格式。

**Reading position 同步**：翻页后 2 秒防抖写入 `.folio/books/<bookId>.json`；打开 Book 时读取。

**Currently reading** = 打开过、且没有标 Finished 的 Book，按最后阅读时间倒序。Finished 由用户在 Book 的右键菜单或阅读器里手动标记。

### 4.8 搜索

- Note：标题 + 正文，走 FTS5 trigram；1–2 个字的查询回退到 `LIKE`。
- Book：书名 + 作者，直接查 `book` 表。
- 结果分「笔记」「书」两组显示；Note 结果显示命中片段。

---

## 5. 界面（Mac）

```
┌──────────────┬────────────┬─────────────────────────────────┐
│ 全部笔记     │ Note 列表  │ 工作 /          [编辑|预览|分栏]│
│ 笔记本       │ ┌────────┐ │ ┌─────────────────────────────┐ │
│  收件箱      │ │📌标题  │ │ │ 标题框                      │ │
│  工作        │ │摘要…   │ │ └─────────────────────────────┘ │
│  读书笔记    │ │时间    │ │  正文编辑区 / 预览区            │
│ 书架         │ └────────┘ │                                 │
│  正在读      │            │                                 │
│  全部书籍    │ 排序：修改 │                                 │
│ 废纸篓       │  时间/标题 │                                 │
└──────────────┴────────────┴─────────────────────────────────┘
```

- 三栏 `NavigationSplitView`。Notebook 按名称排序（中文按拼音），收件箱固定在最前。
- 选中一个 Notebook 时，列表显示它的全部 Note（包括外部子文件夹里的）；来自子文件夹的 Note 标注所在路径。
- Note 列表：置顶的在最前，其余按修改时间倒序或按标题排序，排序方式全局生效、只存在本机。
- 移动 Note：拖到侧边栏的 Notebook 上，或右键「移动到…」。
- 打开 Book 时，第二、三栏合并为阅读区（书架 → 封面网格 → 阅读器）。
- 模式 Tab：工具栏 `.primaryAction` 位置放分段 `Picker`。

---

## 6. 里程碑

| 阶段 | 内容 | 完成标准 |
|---|---|---|
| **M0 骨架** | XcodeGen 工程（macOS target）、FolioKit 三个模块、GitHub Actions 编译 + 单测 | `xcodegen && xcodebuild` 和 `swift test` 在 CI 上通过 |
| **M1 笔记** | Vault 选择、Notebook / Note 增删改移、标题规则、Inbox、All notes、置顶、编辑器高亮、预览、View mode、Attachment、搜索、Trash | 日常记笔记可用；满足性能指标 |
| **M2 同步与外部改动** | VaultWatcher、外部改动重新加载、Conflict copy、未下载文件的处理 | 在 Obsidian 里改一篇，Folio 立刻刷新；两台 Mac 同时改同一篇不丢内容 |
| **M3 电子书** | Book 导入去重、Bookshelf、Currently reading、Finished、PDF 阅读器、EPUB 阅读器、Reading position 同步、Book 搜索 | 读到一半关掉，重开从同一位置继续；另一台 Mac 同步后也从这里继续 |

**MVP = M0 到 M3。** 之后：
- **v0.2**：电子书高亮 → 摘录到 Note，并能从 Note 跳回原文。
- **iOS / iPadOS**：开通付费账号后做；核心模块直接复用，iPhone 用导航栈布局（Notebook 列表 → Note 列表 → 编辑器，右上角只有编辑 / 预览两段），iPad 用三栏。

---

## 7. 前置条件

- **安装 Xcode 26**（需要 macOS 15.6 及以上，本机满足），装完后执行 `sudo xcode-select -s /Applications/Xcode.app`。
- **安装 XcodeGen**：`brew install xcodegen`。
- **Apple ID**：在 Xcode 里登录免费账号即可，Mac 版用「Sign to Run Locally」签名，不会过期。
- **以后做 iOS 时**：需要 Apple Developer 付费账号（99 美元/年），开发签名有效期一年，或走 TestFlight。Vault 仍然用「选择文件夹」的方式，不需要额外的 iCloud 权限。

---

## 8. 风险

| 风险 | 应对 |
|---|---|
| iCloud Drive 同步延迟不可控（有时几十秒） | 保存与同步解耦，绝不阻塞编辑；外部改动按 4.3 的流程处理 |
| `NSFilePresenter` 漏掉某些外部改动 | 启动和回到前台时补一次修改时间比对 |
| FTS5 trigram 搜 1–2 个汉字无效 | 短查询回退到 `LIKE '%x%'`，在 1 万篇规模下仍是毫秒级 |
| 外部改名导致置顶丢失 | 已接受；Folio 内的改名和移动会同步更新 `pins.json` |
| 外部工具把 Note 放进更深的目录，导致 Attachment 相对链接与 Folio 的写法不同 | 预览按 Note 实际所在目录解析相对路径，不假设深度 |
| EPUB 排版千奇百怪 | 注入的 CSS 只控制分栏和主题，尽量不覆盖书本身的样式；问题书单独记录 |
| TextKit 2 在超大文件（>1MB）上的表现 | 超过阈值时关闭高亮，退化为纯文本 |
| Attachments 越积越多 | MVP 不清理；以后加「清理未引用的附件」 |
