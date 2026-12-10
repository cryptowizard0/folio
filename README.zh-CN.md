<div align="center">

<img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="Folio App Icon" width="112" height="112" />

# Folio

**原生 macOS Markdown 笔记本 + 电子书阅读器，内置 CLI 与 AI Agent 支持**

纯本地 `.md` 文件 · iCloud Drive 无感同步 · 零服务器零锁定 · 1 万篇笔记毫秒级响应

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-15.6%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 15.6+" />
  <img src="https://img.shields.io/badge/Swift-6-4F6BED?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-374151?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Data-Plain%20Markdown%20%2B%20iCloud-4F6BED?style=flat-square" alt="Plain Markdown" />
  <img src="https://img.shields.io/badge/NEW-Built--in%20CLI%20%26%20Agent%20Skill-F0883E?style=flat-square" alt="Built-in CLI and Agent Skill" />
</p>

<p>
  <a href="#核心特性">核心特性</a> ·
  <a href="#新功能内置-cli-与-ai-agent-协作">CLI 与 AI Agent</a> ·
  <a href="#性能实测">性能实测</a> ·
  <a href="#vault-目录结构">数据透明</a> ·
  <a href="#快捷键速查">快捷键</a> ·
  <a href="#路线图">路线图</a> ·
  <a href="#从源码构建与开发">开发者指南</a>
</p>

</div>

---

## 为什么是 Folio？

记笔记和读电子书，本该轻快、纯粹，且数据完全属于你自己。

Folio 放弃了 Electron 的笨重与云端数据库的绑定，用 **Swift 6 + SwiftUI** 原生打造：你的 **Vault（资料库）** 只是 Finder 里一个普通文件夹——**Notebook（笔记本）** 是文件夹，**Note（笔记）** 是纯 `.md` 文件，**Book（书）** 就在同一个书架里。你可以用 Folio 沉浸写作与阅读，随时用 Obsidian、VS Code 打开同一份文件，也可以直接让 **Claude Code、Codex、Antigravity** 安全地帮你检索、记录和整理。

<p align="center">
  <img src="docs/images/screenshot.png" alt="Folio 三栏界面：笔记本、笔记列表与分栏 Markdown 编辑预览" width="100%" />
</p>

---

## 核心特性

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📝 专注的 Markdown 写作</h3>
      <ul>
        <li><strong>经典三栏布局</strong>：笔记本 → 笔记列表 → 编辑区，支持置顶、收件箱、按修改时间或标题（中文拼音）排序</li>
        <li><strong>编辑 / 预览 / 分栏</strong>：右上角一键切换（<code>⌘1</code> / <code>⌘2</code> / <code>⌘3</code>），新建自动进编辑，已有笔记记住本机偏好</li>
        <li><strong>TextKit 2 增量高亮</strong>：只重算当前编辑段落，长笔记依然跟手；预览支持完整 GFM（表格、任务列表、代码高亮）与分栏滚动同步</li>
        <li><strong>图片即附件</strong>：拖拽或粘贴图片自动归档至 <code>Attachments/</code> 并写入相对路径，跨笔记本移动不断链</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>📚 一体化电子书架（EPUB & PDF）</h3>
      <ul>
        <li><strong>导入即去重</strong>：基于内容指纹识别同一本书，重命名也不丢失阅读位置；分「正在读」与「全部书籍」，手动标记「读完」</li>
        <li><strong>自研轻量 EPUB 阅读器</strong>：CSS 多栏左右翻页，支持目录跳转、字号与行距调节、白 / 米黄 / 深色三种阅读主题</li>
        <li><strong>原生 PDF 阅读器</strong>：基于系统 PDFKit，支持文档大纲目录、缩放及单页 / 连续滚动切换</li>
        <li><strong>阅读位置跨设备同步</strong>：每本书独立状态文件，两台 Mac 同时读不同的书互不冲突</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🗂️ 纯文件与无感同步</h3>
      <ul>
        <li><strong>零锁定、不污染文件</strong>：Folio 绝不往正文写入 YAML front matter（已有 front matter 原样保留）</li>
        <li><strong>iCloud Drive 原生同步</strong>：没有服务端、不需要注册账号，Vault 在 Finder 中完全透明可见</li>
        <li><strong>并发与冲突保护</strong>：所有文件读写经 <code>NSFileCoordinator</code> 原子协调；多端或外部编辑器同时修改时自动保留本地内容，并将外部版本存为 <strong>Conflict copy（冲突副本）</strong></li>
        <li><strong>30 天可恢复废纸篓</strong>：删除笔记、笔记本或书籍均先移入 <code>.Trash/</code>，随时一键还原到原位置</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>⚡ 原生速度与中文全文检索</h3>
      <ul>
        <li><strong>毫秒级冷启动</strong>：冷启动到可编辑仅 <strong>260–340ms</strong>，空闲内存约 <strong>60MB</strong></li>
        <li><strong>中文友好的全文搜索</strong>：基于 SQLite FTS5 <code>trigram</code> 分词器（1–2 字自动回退 <code>LIKE</code>），1 万篇笔记下检索仅需 <strong>0.2–23ms</strong></li>
        <li><strong>统一搜索入口（<code>⌘K</code>）</strong>：一次搜索同时命中笔记（标题 + 正文）与书籍（书名 + 作者），分组呈现命中摘要</li>
        <li><strong>极简依赖</strong>：全项目仅 3 个第三方库（<code>swift-cmark</code>、<code>GRDB.swift</code>、<code>ZIPFoundation</code>）</li>
      </ul>
    </td>
  </tr>
</table>

---

## 新功能：内置 CLI 与 AI Agent 协作

> **✨「Agent 友好化」第一期现已就绪。** `Folio.app` 直接内置了 `folio` 命令行工具与一套官方 Agent Skill，二者随 App 一体分发、永远保持同版本。

直接让 AI Agent 用 `sed` / `mv` / `rm` 操作笔记目录，很容易破坏文件名规则、丢失置顶状态、弄断图片链接，甚至覆写你在 App 里刚写到一半的草稿。通过 `folio` CLI，**Claude Code、Codex、Antigravity** 可以像可靠协作者一样安全读写你的 Vault。

### 一步完成配置

打开 **Folio → 设置（`⌘,`）→「命令行与 Agent」**，点击**「复制命令」**并在终端执行即可。它等价于：

```sh
/Applications/Folio.app/Contents/MacOS/folio setup --vault '<你的 Vault 路径>'
```

这条命令会安全、幂等地完成三件事：

1. **安装命令**：将 `~/.local/bin/folio` 软链到 `Folio.app/Contents/MacOS/folio`（可用 `--bin-dir` 自定义；若不在 `PATH` 中会自动给出配置提示）
2. **自动挂载 Agent Skill**：自动检测本机已安装的 Agent 并建立软链，App 升级后 Skill 同步更新：
   - **Claude Code**：`~/.claude/skills/folio`
   - **Codex**：`~/.agents/skills/folio`
   - **Antigravity**：`~/.gemini/config/skills/folio`
   - 也支持 `--skill-dir` 手动指定目录，或 `--copy` 复制安装（给不跟随软链的 Agent 使用）
3. **绑定默认 Vault**：写入 `~/.config/folio/config.json`，后续无需反复传 `--vault`

### 在 Agent 里直接自然语言对话

配置完成后，新开一个 Agent 会话即可直接吩咐：

- *「帮我搜一下 Folio 里关于 Q4 复盘的笔记」* → 走本地 FTS5 索引毫秒检索并返回摘要
- *「把刚才这段会议结论存到工作笔记本」* → 经 stdin 原样写入，保留反引号、`$VAR` 与代码块，`Folio.app` 实时刷新出现
- *「帮我整理一下收件箱」* → 自动浏览摘要与大纲，先列出分类方案表格并经 `--dry-run` 预演，等你确认后再移动、重命名或归档
- *「我最近在读哪几本书？读到哪了？」* → 查询「正在读」书单与人类可读的阅读位置（PDF 页码或 EPUB 章节位置）
- *「清空废纸篓」* → 强制先 `--dry-run` 列出清单，确认后才带 `--confirm` 执行

### 终端常用命令速查

```sh
# 纵览与检索
folio status                                          # Vault 概况：各 Notebook 笔记数、书架、废纸篓与 iCloud 状态
folio search "周报" --json                             # 同时搜索 Note（标题+正文）与 Book（书名+作者）
folio note list --notebook 工作 --limit 20             # 分页浏览（置顶优先，按修改时间倒序；支持 --tag）

# 按需读取（对长笔记极省 Agent 上下文）
folio note get <NoteID> --outline                     # 先看标题大纲与行号
folio note get <NoteID> --lines 10:40                 # 只读需要的行区间

# 安全写入与编辑（乐观锁防覆盖）
echo "- 补充一条待办" | folio note edit <NoteID> --append-stdin --if-match <revision>
folio note edit <NoteID> --replace "旧文案" --with "新文案" --if-match <revision>
folio attachment add ~/Desktop/chart.png --note <NoteID>

# 整理、书架与废纸篓（高风险操作均支持 --dry-run 预演）
folio note move <NoteID> --to 归档 --dry-run
folio book list --reading                             # 查看正在读的书
folio book import ~/Downloads/book.epub               # 导入电子书并自动去重
folio trash list && folio trash restore <TrashID>     # 查看或还原废纸篓条目
```

<details>
<summary><strong>完整命令组与安全机制说明（点击展开）</strong></summary>

#### 11 个命令组

| 命令组 | 能力说明 |
|---|---|
| `setup` / `init` / `config` | 一键安装 CLI 与 Skill、初始化新 Vault、查看或修改默认配置 |
| `status` / `sync` | 查看 Vault 全貌与 iCloud 未下载/冲突计数；主动增量同步索引 |
| `search` | 全文检索 Note（标题+正文）与 Book（书名+作者），支持按类型与笔记本过滤 |
| `notebook` | `list` / `create` / `rename` / `delete`（保护 Inbox 不可改名或删除） |
| `note` | `list` / `get` / `create` / `edit` / `rename` / `move` / `pin` / `unpin` / `delete` |
| `attachment` | `add` 添加图片至 `Attachments/` 并输出相对路径 Markdown 链接 |
| `book` | `list` / `info` / `import` / `finish` / `delete` |
| `trash` | `list` / `restore` / `empty`（清空强制要求 `--confirm`） |

#### 为并发与自动化设计的 6 条护栏

- **结构化 JSON 协议**：任意命令加 `--json` 后，stdout 只输出单份 JSON；错误统一输出到 stderr：`{"error": {"code", "message", "hint"}}`，并严格返回固定退出码（`0` 成功、`2` 参数错误、`3` 未找到、`4` 版本冲突、`5` 匹配不唯一、`6` 未配置 Vault、`7` iCloud 未下载、`8` 受保护对象、`9` 权限/IO 错误）。
- **乐观锁防覆盖**：编辑前由 `folio note get` 获取 `revision`，写入时传 `--if-match <revision>`；若文件期间被其他端改过，立刻返回 `revision_mismatch`（退出码 `4`），绝不静默覆盖。若恰好撞上 `Folio.app` 1 秒自动保存窗口内的未保存输入，App 会保留本地稿并将 CLI 版本另存为 **Conflict copy**。
- **不污染 front matter**：编辑时按字节原样保留磁盘上已有的 YAML front matter；若传入的正文以 front matter 开头会被明确拒绝。
- **预演与废纸篓兜底**：覆盖编辑、移动、删除均支持 `--dry-run` 预演；所有删除均进入 30 天 **Trash**，`folio trash empty` 必须显式传入 `--confirm`。
- **独立索引，不碰 App 沙盒**：CLI 以非沙盒进程运行，维护独立的本地缓存索引（`~/Library/Caches/folio-cli/`）。全局查询前自动增量对账；连续批量查询可先运行一次 `folio sync`，后续加 `--no-sync` 跳过磁盘扫描（1 万篇 Vault 首次建索引约十几秒）。
- **完整帮助与架构设计**：每个子命令参数以 `folio <子命令> --help` 为准，架构取舍见 [ADR 0002](docs/adr/0002-bundled-cli-with-separate-index.md)。

</details>

---

## 性能实测

以下为 **10,000 篇 Note（共 15 MB Markdown，分布在 20 个 Notebook）** 测试 Vault 上的 Release Universal `.app` 实测数据（测试环境：Apple M2 · 16 GB · macOS 15.6，详细测试方法与优化记录见 [docs/perf.md](docs/perf.md)）：

| 指标 | 设计目标 | 1 万篇实测表现 | 状态 |
|---|---|---|---|
| **冷启动到可编辑** | ≤ 500 ms | **260 – 340 ms** | ✅ 达标 |
| **1 万篇中文全文搜索** | ≤ 100 ms | **0.2 – 23 ms**（中位数） | ✅ 达标 |
| **切换笔记（编辑 / 分栏）** | ≤ 50 ms | **11 ms**（编辑）/ **28 ms**（分栏） | ✅ 达标 |
| **后台对账期间切换笔记** | ≤ 50 ms | **0.8 ms**（p95 1.0 ms） | ✅ 达标 |
| **空闲内存（沙盒内）** | ≤ 80 MB | **58 – 62 MB**（启动后，采用 `NSTableView` 虚拟化） | ✅ 达标 |
| **Universal 安装包体积** | ≤ 25 MB | **19.8 MB**（arm64 + x86_64，含内置 CLI 与 Skill） | ✅ 达标（CI 每次校验） |

---

## Vault 目录结构

你的全部笔记与书籍都以人类可读的普通文件存放，打开 Finder 一目了然：

```text
iCloud Drive/Folio/                     ← 你选定的 Vault 文件夹
├── Notebooks/
│   ├── 收件箱/                          ← 固定 Inbox，自动创建，不可删除或改名
│   ├── 工作/
│   │   └── 周报 2026-W49.md             ← Title 即文件名，纯净 Markdown
│   └── 读书笔记/
│       └── 人类简史 摘录.md
├── Attachments/
│   └── 20261204-153012-a1b2.png        ← 粘贴/拖入的图片，全局统一存放
├── Books/
│   ├── 人类简史.epub                    ← 导入的电子书原文件
│   └── SICP.pdf
├── .folio/
│   ├── pins.json                       ← 置顶列表（不改动笔记文件修改时间）
│   └── books/
│       └── <bookId>.json               ← 每本书独立的阅读位置与状态，跨设备无冲突
└── .Trash/
    ├── manifest.json                   ← 记录原路径与删除时间，30 天自动清理
    └── <删除时间>-<原名>/
```

---

## 快捷键速查

| 类别 | 快捷键 | 功能 |
|---|---|---|
| **内容管理** | `⌘N` / `⌘⇧N` | 新建笔记 / 新建笔记本 |
| **检索与导入** | `⌘K` / `⌘⇧I` | 全局搜索（笔记与书） / 导入电子书（EPUB / PDF） |
| **视图模式** | `⌘1` / `⌘2` / `⌘3` | 切换 **编辑** / **预览** / **分栏** |
| **文本格式** | `⌘B` / `⌘I` | 粗体 / 斜体 |
| **PDF 阅读** | `⌘-` / `⌘0` / `⌘=` | 缩小 / 适合宽度 / 放大 |
| **EPUB 阅读** | `←` `→` / `Space` / 触控板轻扫 | 左右翻页 |

---

## 路线图

- [x] **macOS MVP（M0–M3）**：三栏笔记、Markdown 编辑 / 预览 / 分栏、中文全文搜索、iCloud Drive 同步与冲突副本、EPUB / PDF 阅读器与阅读位置同步、30 天废纸篓
- [x] **Agent 友好化 第一期**：App 内置 `folio` CLI、官方 Agent Skill、`folio setup` 一键配置、设置页复制入口、乐观锁与安全护栏
- [ ] **v0.2 深度阅读联动**：电子书高亮与批注 → 一键摘录到 Note，并支持从 Note 跳回原文位置
- [ ] **iPadOS / iOS 客户端**：核心层 `FolioKit` 已完全平台无关，后续开通 Apple Developer 账号后补齐移动端界面

---

## 从源码构建与开发

### 技术栈

`Swift 6` · `SwiftUI` · `TextKit 2` · `swift-cmark (GFM)` · `GRDB (SQLite FTS5)` · `PDFKit` · `WKWebView` · `ZIPFoundation` · `iCloud Drive`

### 环境要求

- **macOS 15.6+**，**Xcode 26**
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)**：`brew install xcodegen`
- **免费 Apple ID 即可**（Mac 端使用 Sign to Run Locally 本地签名，不过期；未来做 iOS 端需要付费开发者账号）

### 构建与运行

```sh
# 1. 生成 Xcode 工程并打开（.xcodeproj 不提交至仓库）
xcodegen generate && open Folio.xcodeproj

# 2. 在 Xcode 中选择 Folio scheme 运行（⇧⌘R）或归档 Release 版本
```

<details>
<summary><strong>测试、命令行开发构建与常见问题（点击展开）</strong></summary>

#### 运行测试与开发构建

```sh
# 核心模块 FolioKit 单元测试（设置 FOLIO_PERF=1 可运行 1 万篇性能基准测试）
cd Packages/FolioKit && swift test

# folio CLI 黑盒测试（位于 Packages/FolioCLI）
cd Packages/FolioCLI && swift test

# 在仓库根目录单独构建 CLI（产物位于 .build/debug/folio）
swift build --product folio

# 无 Xcode 时仅检查 App 层编译（根目录 Package.swift 仅供开发检查用）
swift build --product FolioDevApp

# 重新生成 App 图标（代码绘制，输出至 Resources/Assets.xcassets）
swift scripts/make-icon.swift
```

#### 打包结构与开发注意事项

- **内嵌二进制命名**：`folio` 随 App 打包在 `Folio.app/Contents/MacOS/folio`，面向用户的 Skill 在 `Skills/folio/` 并打包至 `Contents/Resources/Skills/folio/`。由于 macOS 默认不区分大小写，`Folio` 与 `folio` 会冲突，因此 App 主可执行文件名为 `FolioApp`，CLI 的 Xcode Target 名为 `FolioCLIMain`（开发构建下 `folio setup` 会链接仓库内的 `Skills/folio`）。
- **SQLite 链接报错**：本机执行 `swift test` 或 `swift build` 时若报找不到 `_sqlite3_snapshot_*`，请附带环境变量：
  ```sh
  LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift test
  ```
- **大 `build/` 目录导致 `swift build` 卡住**（[#15](https://github.com/cryptowizard0/folio/issues/15)）：仓库根目录存在很大的 `build/` 时，可将构建产物指定到仓库外：
  ```sh
  swift build --product folio --scratch-path /tmp/folio-build
  ```

</details>

---

## 文档导航

| 文档 | 内容 |
|---|---|
| [docs/MVP.md](docs/MVP.md) | MVP 完整产品与架构方案 |
| [docs/perf.md](docs/perf.md) | 1 万篇 Note 性能基准实测与调优记录 |
| [GLOSSARY.md](GLOSSARY.md) | 领域术语表（Vault、Notebook、Note、Book 等） |
| [docs/adr/](docs/adr/) | 架构决策记录（[0001 Vault 目录](docs/adr/0001-vault-is-a-user-chosen-folder.md) · [0002 内置 CLI 与独立索引](docs/adr/0002-bundled-cli-with-separate-index.md)） |
| [docs/cli-agent-acceptance.md](docs/cli-agent-acceptance.md) | 内置 CLI 与 Agent 联调手动验收清单 |
| [Skills/folio/SKILL.md](Skills/folio/SKILL.md) | 随 App 内置分发的官方 Agent Skill |
