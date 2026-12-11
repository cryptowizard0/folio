# 性能验收（1 万篇 Note）

Ticket #8，对照 spec #1 的性能指标。先测的是 **Vault** 接口层和 SwiftPM 的 dev 构建（`FolioDevApp`）；装上 Xcode 26.3 后，安装包和冷启动又在 Xcode 打的 Release `.app`（沙盒内）上测了。还没测的项目列在最后。

测量环境：Apple M2、16 GB 内存、macOS 15.6.1、Swift 6.1.2（Command Line Tools）、release 构建（`-c release`），系统自带 SQLite 3.43。

## 测试数据

`scripts/generate-vault.swift` 生成一个测试 **Vault**，内容由种子决定（同一个种子每次生成的内容都一样）：

```sh
scripts/generate-vault.swift /tmp/folio-perf/Vault            # 默认 10,000 篇，--notes N、--seed S 可调
```

- 10,000 篇 **Note**，共 15 MB Markdown，文件夹共 43 MB；中文为主，夹杂英文、列表、任务列表、代码块；约 10% 是长文
- 分布在 20 个 **Notebook**（含 **Inbox**）里，约 10% 在 Obsidian 式的子文件夹里，约 1% 直接放在 `Notebooks/` 下，约 5% 带 front matter
- 修改时间随机分布在三年内
- 每篇都含「全文搜索」，每 10 篇含一次「Swift」，「龘」不出现，方便基准测试有确定的命中

## 方法

1. **Vault 层基准测试**：`Packages/FolioKit/Tests/FolioCoreTests/PerformanceTests.swift`。它会调用生成脚本，在临时目录造一个 1 万篇的 Vault，以后的运行直接复用。默认跳过，设了 `FOLIO_PERF=1` 才跑，CI 已设置。

   ```sh
   cd Packages/FolioKit
   FOLIO_PERF=1 LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift test --filter Performance
   ```

   测试内容：搜索（9 个查询，每个取 5 次的中位数，要求 ≤ 100ms）、从编辑过的 **Note** 切换到另一篇（保存 + 读取，9 次的中位数，要求 ≤ 50ms）、启动或切回 App 时检查外部改动期间切换 **Note**（p95 ≤ 50ms，之后排进 worker 的对账 ≤ 50ms），以及没有索引时给 1 万篇建索引（≤ 90 秒；spec 没有给这一项定指标，这条测试用来防止建索引的耗时随 Note 数平方增长。本机约 16.5 秒，CI 的机器慢约 3 倍，要 43–60 秒；平方增长的旧实现本机 43.7 秒，CI 上约 130 秒，仍会被拦住）。第一次运行要生成 Vault 并建索引，debug 构建下约 40 秒；之后约 3 秒。

2. **计时工具**：`Tools/FolioPerf`（只在根目录的 dev `Package.swift` 里），按 App 启动的顺序调用 Vault 接口并计时，最后打印进程内存。每次测量都开一个新进程：

   ```sh
   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build -c release --product FolioPerf
   /usr/bin/time -l .build/release/FolioPerf /tmp/folio-perf/Vault /tmp/folio-perf/index.sqlite --rebuild  # 没有索引（新 Mac 首次启动）
   /usr/bin/time -l .build/release/FolioPerf /tmp/folio-perf/Vault /tmp/folio-perf/index.sqlite            # 已有索引（以后每次启动）
   ```

3. **dev App**：`FOLIO_DEV_VAULT=<文件夹>` 让 SwiftPM 构建的 `FolioDevApp` 直接打开这个文件夹，不弹选择框、不用书签（security-scoped 书签只能在创建它的那个 App 里解析）。它还会在 stderr 打出启动里程碑，时间从进程启动算起。这些钩子在 `App/Shared/DevLaunch.swift` 里，用 `#if SWIFT_PACKAGE` 包住，不会编进 Xcode 构建的正式 App。内存用 `footprint <pid>` 读，即 Activity Monitor「内存」一栏的数字。

   ```sh
   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build -c release --product FolioDevApp
   FOLIO_DEV_VAULT=/tmp/folio-perf/Vault .build/release/FolioDevApp
   ```

   注意：dev App 没有沙盒，索引会写到真实的 `~/Library/Application Support/Folio/Index/` 下（1 万篇约 54 MB），测完记得删掉。

## 结果

### 对照 spec 指标

| 指标 | 目标 | 测得（1 万篇） | 结论 |
|---|---|---|---|
| 搜索（Vault 层） | ≤ 100ms | 中位数 0.2–23ms。命中全部 1 万篇的「全文搜索」从 41ms 降到 19ms（见下面「修掉的问题」第 4 条）；1–2 个字走 `LIKE` 的 17–23ms | 达标 |
| 切换 **Note**（Vault 层：下载状态 + 读正文） | ≤ 50ms | 中位数 0.8ms，p95 1.0ms | 达标 |
| 启动或切回 App 时检查外部改动期间切换 **Note** | ≤ 50ms | 修复前：要排在约 1.2 秒的全量对账后面；修复后：中位数 0.8ms，p95 1.0ms，最大 2.1ms | 修复后达标 |
| 从编辑过的 **Note** 切走（保存 + 读下一篇） | ≤ 50ms | 修复前：中位数 11.6ms，p95 26ms，最大 140ms；修复后：中位数 2.8ms，p95 3.3ms | 修复后达标 |
| 冷启动到可编辑（Release `.app`，已有索引） | ≤ 500ms | Folio 退出后再打开：进程启动后 260–340ms 到 `Ready to edit`。`sudo purge` 清空磁盘缓存后：603 / 941 / 1075ms；同样条件下一个空的 SwiftUI App 要 1540–1752ms，见下面「冷启动」 | 正常的冷启动达标；`purge` 后超出的部分是系统框架和字体从磁盘重新加载，空 App 也一样 |
| 切换 **Note**（Release `.app`，在列表里点选） | ≤ 50ms | 正文进编辑器：中位数 28ms，p95 35ms，最大 38ms（分栏模式，34 次）。第一次显示预览要启动 WebKit：204–411ms | 达标（第一次打开预览除外） |
| 空闲内存（Release `.app`，沙盒内） | ≤ 80MB | Note 列表换成 `NSTableView` 后（#11）：启动后、没打开 Note：58–62MB；打开 Note 后 76MB，切换 25 篇后 80–81MB。用过预览后 WebKit 的 3 个辅助进程另占约 48MB，见下面「空闲内存」 | 启动后达标；打开 Note 后在 80MB 上下 |
| 安装包 | ≤ 25MB（原为 15MB，内置 `folio` CLI 后上调） | Xcode 26.3 打的 Release、universal（arm64 + x86_64）`Folio.app`：9.3MB（每个架构约 5MB，预览资源约 150KB）。没 strip 时是 17.5MB，所以 Release 配置改成每次构建都 strip，符号留在 dSYM 里。内置 `folio` CLI 后（#16）CI 实测 19.8MB（Xcode 26.6），见下文 | 达标（CI 每次都检查） |

### Vault 层分项（`FolioPerf`，release）

| 操作 | 没有索引 | 已有索引 |
|---|---|---|
| `Vault.open` | 6–16ms | 6–13ms |
| `notebooks()` | 4–7ms | 3–6ms |
| `notes(.allNotes)`（启动时的第一次，SQLite 页缓存是冷的） | —（索引为空） | 62–126ms |
| `notes(.allNotes)`（之后每次） | 45–53ms | 44–45ms |
| `notes(.allNotes, sortedBy: .title)`（按拼音排序） | 146–163ms | 150–153ms |
| `notes(.notebook("工作"))`（约 500 篇） | 2.5ms | 2.3ms |
| 启动后的 `reconcile(.everything)` | 修复前 43.7 秒，修复后 14.1–15.2 秒 | 1.2–1.3 秒（没有改动） |
| 启动 / 切回 App：`checkForChanges()`（不占 worker 队列） | 1.2 秒 | 1.2–1.3 秒（没有改动） |
| 启动 / 切回 App：`reconcile(找到的范围)`（占 worker 队列） | 13.8 秒（1 万篇都是新的） | 0.2–0.3ms（没有改动） |
| 进程内存峰值（`peak memory footprint`） | 修复前 167MB，修复后 29MB | 修复前 150MB，修复后 34MB |

dev App 首次打开（没有索引）：880ms 时列表出现，但还是空的，16.5 秒后后台对账完成、列表填满，之后空闲内存 68MB。

### 冷启动（Release `.app`）

Xcode 26.3 打的 Release、universal `Folio.app`，沙盒内，打开 1 万篇的 Vault（已有索引）。用 `scripts/measure-launch.sh` 测：它打开 App，读出 `Launch step` 和 `Ready to edit` 这两个 signpost 事件，时间从内核启动进程算起（`kinfo_proc.p_starttime`）。Instruments App Launch 模板的「Process Creation」阶段把挂接工具的时间也算了进去，比实际长，所以不用它的数字。

- **一般的冷启动**（Folio 退出后再打开，系统框架还在内存里）：260–340ms 到 `Ready to edit`，达标。
- **`sudo purge` 之后**：一开始是 975–1140ms。分解下来，约一半是创建预览的 `WKWebView`：加载 WebKit、启动 3 个辅助进程。所以预览的 web view 改成第一次在预览或分栏模式里显示 Note 时才创建（`PreviewController.makeWebViewIfNeeded`，有 `Create preview web view` signpost），不再在启动时创建。这和 spec 里「启动时就创建预览 WebView」的决定不同：代价是第一次打开预览要多等 WebKit 启动的时间。改完后：603 / 941 / 1075ms（波动大）。
  - 进程启动 → `FolioApp` 初始化：98–155ms
  - 建窗口 → 第一个 `.task`：440–770ms
  - 打开 Vault + 读出列表：约 150ms

  又测了一轮：755 / 996 / 1041ms。
- **对照**：一个空的 SwiftUI App（一个 `NavigationSplitView`、几行中文、几个 SF Symbols，`/tmp` 里临时写的，没有提交），同样每次先 `purge`，和 Folio 交替测了两次三轮：1540 / 1752 / 1630ms 和 1687 / 1710 / 1702ms 才显示出窗口，比 Folio 还慢。（它是直接运行的单个可执行文件，不是 `.app`，条件不完全一样。）所以 `purge` 之后建窗口那一段，主要是 SwiftUI、AppKit、中文字体、SF Symbols 从磁盘重新加载，任何 SwiftUI App 都要付；Folio 自己的代码在冷启动里只占约 150ms。

### 切换 Note（Release `.app`）

用 `/usr/bin/log stream --signpost --style compact --predicate 'subsystem == "io.github.cryptowizard0.folio"'` 录下 `Switch Note` 和 `Preview render`，在 1 万篇的 Vault 里连续点选 Note：

- 分栏模式 34 次：正文进编辑器的中位数 28ms，p95 35ms，最大 38ms；预览随后渲染完，中位数约 22ms。编辑模式做的事是分栏模式的一部分，不会更慢。
- 预览模式：32ms、11ms（只录到 2 次）。
- 第一次显示预览：204–411ms，其中要创建 web view、启动 WebKit 的辅助进程。
- Note 列表换成 `NSTableView` 后（#11），编辑模式切换 25 次：中位数 11ms，p95 15ms，最大 28ms。

### 空闲内存（Release `.app`）

`footprint <pid>`（即 Activity Monitor「内存」一栏），1 万篇的 Vault，每一步后等 10–25 秒。#11 把 Note 列表从 SwiftUI `List` 换成了 `NSTableView`（`NoteTable.swift`），下表前两列是同一台 Mac 上交替运行 main 和改后的版本测的：

| 状态 | SwiftUI `List` | `NSTableView` |
|---|---|---|
| 启动后、没打开 Note（3 次） | 68 / 71 / 71MB | 58 / 59 / 62MB |
| 打开第一篇 Note（编辑模式） | 87MB | 76MB |
| 连续切换 25 篇 | 98MB | 80MB、81MB（两次） |

换之前更早测的：连续切换 50 篇 102MB，之后不再上涨；分栏模式切换 35 篇 103MB。换之后只测到切换 25 篇。

用过预览后，WebKit 的 GPU、Networking、WebContent 三个辅助进程另占约 14 + 29 + 5 = 48MB，Activity Monitor 不算进 Folio。

用 `heap`、`vmmap --summary` 和 `MallocStackLogging=lite`（`open --env MallocStackLogging=lite Folio.app`，再 `malloc_history <pid> -allBySize`）分解：

- **启动后的 66–76MB**（换成 `NSTableView` 之前）：约 45MB 是系统和 SwiftUI 的基线（200 篇的 Vault 启动后约 45MB）。1 万篇多出约 21–25MB，其中最大的是 SwiftUI `List` 给全部 1 万行各建的一套记录（`ListOutlineItem`、`_NSOVRowEntry`、view list ID、`AnyHashable<NoteID>` 各约 1 万个），估计 10–15MB；其次是 Note 的标题、摘要、路径等字符串，约 5.7MB。SQLite 只占 0.4MB 堆内存（vmmap 里约 4MB 的「SQLite page cache」区是空的，不算进 footprint）。
- **打开第一篇 Note 多出的约 20MB**：约 10MB 是堆（TextKit 排版、字体、辅助功能对象），约 8MB 是绘制编辑区用的 IOSurface 和 Metal 资源，其余是加载进来的代码。基本是系统的开销。
- **之后切换多出的 6–13MB**：各种缓存，几十篇后不再上涨。

试过两个小改动，都没留下：

- 摘要按显示宽度截断（中文从 120 字减到 60 字，加一个迁移截短已存的摘要）：摘要平均从 117 字降到 70 字，但实测只省约 1.3MB，为此长期保留一个迁移不划算。
- 调小 SQLite 缓存：SQLite 本来只占 0.4MB，省不了什么。

剩下唯一明显的办法是把 Note 列表换成只为可见行建视图的 `NSTableView`（#11）。换了以后，启动后省约 10MB，切换 25 篇后省约 18MB（上表）：`List` 给 1 万行各建的记录没有了，表格只为屏幕上的二十来行建 cell，并且复用。每个 cell 里仍是 SwiftUI 的 `NoteRow`，样式不变。

### 找相似 Note（`folio note related`，#32）

只有 CLI 的索引带词项索引（`NoteIndex+Terms.swift`），App 的索引不变。`PerformanceTests` 里的「找相似 Note」那条测试用 CLI 的打开方式另建一份索引（`CLIIndex/`），和 App 那份分开。本机测得（机器同时有别的负载，数字偏高）：

| 操作 | release | debug |
|---|---|---|
| `relatedNotes`（9 篇的中位数） | 0.11–0.3 秒 | 0.4 秒 |
| 增量对账（没有改动）+ `relatedNotes`，即 `folio note related` 做的事 | 1.4–1.6 秒 | 1.8 秒 |
| 没有索引时建索引（带词项索引） | 约 31 秒（同一轮里 App 的索引约 20 秒） | — |

- 索引文件 67MB，App 的那份约 54MB。
- 词项按 Note 存（主键 `(doc_id, term_id)`），不按词项建索引。最初按词项存（主键 `(term_id, doc_id)`）时，每写一篇 Note 都要改动散在各处的约 100 个页面，建索引要约 48 秒，是 App 的 3 倍；改成按 Note 存以后，每篇只在表尾追加。代价是查询时要扫两遍词项表（一遍算文档频率，一遍打分），1 万篇时约 0.1–0.3 秒。
- `NLTokenizer` 只建一个、加锁复用：每篇新建一个要多花约 1.6 秒。

## 修掉的问题

1. **建索引的耗时随 Note 数平方增长，每次保存都要扫一遍全部 Note**（`NoteIndex`）。`note_fts.path` 是 `UNINDEXED` 列，`DELETE FROM note_fts WHERE path = ?` 每次都扫描整个全文表。所以每次保存或重新索引一篇 **Note**，耗时都和 Vault 里的 Note 总数成正比。新迁移 `v3-ticket8-note-fts-rowid` 给 `note` 表加了 `fts_rowid`，按 rowid 删除全文行。迁移时会把旧索引里的对应关系补上，不用重建。效果：1 万篇建索引从 43.7 秒降到 14–15 秒（debug 下从 48 秒降到 19 秒）；保存从 O(n) 变成 O(1)，「从编辑过的 Note 切走」的 p95 从 26ms 降到 3.3ms。
2. **对账时内存暴涨**（`NoteFileState`、`noteFiles(under:)`、`CoordinatedFiles.read`）。对账在 Vault worker 的一次调用里遍历全部 Note，而 GCD 每个任务结束时才释放一次 autorelease pool。所以每个文件的 File Provider 查询、目录枚举、`NSFileCoordinator` 产生的临时对象，都要攒到全部 1 万篇处理完才释放：没有改动的对账会让进程常驻内存从 24MB 涨到 82MB，建索引时峰值 167MB。现在每个文件各用一个 autorelease pool：峰值降到 29–34MB，对账后常驻内存 31MB。

3. **启动和每次切回 App 时的全量对账占住 Vault worker 约 1.2 秒**（代码审查后修复）。worker 是串行队列，这段时间里点选 **Note**、保存、搜索都要排队，切换 **Note** 会超过 50ms。现在分两步：`Vault.checkForChanges()` 只读不写、不拿 mutation 锁，在串行队列之外（`VaultWorker.runAlongside`）查一遍每个文件的修改时间和 iCloud 状态，找出和索引不一致的路径；然后只把这些路径交给串行队列上的 `reconcile(.paths)`。没有改动时 worker 只被占用 0.2ms；检查进行中切换 **Note** 的 p95 是 1.0ms（`FolioPerf` 和新的基准测试都测这一项）。为了让一次报告几千个路径（新 Mac 首次启动）也不变慢，`.paths` 范围的对账改成了和路径数成线性关系：1 万个路径 13.8 秒，和 `.everything` 一样。检查本身仍要 1.2 秒，约一半花在每个文件的 iCloud 资源属性查询上，只是不再挡住别的操作。

4. **命中很多 Note 的搜索慢**（`NoteIndex+Search.swift`）。搜索把每个命中按 `note.path = note_fts.path` 连回 `note` 表；`note_fts.path` 是 FTS5 的 UNINDEXED 列，每个命中都要先从 FTS 的内容表里读出 path。「全文搜索」命中全部 1 万篇时，这一步占了一半时间，在 CI 的 runner 上要 137ms，超过 100ms。现在改用 `note.fts_rowid = note_fts.rowid` 连接，加上迁移 `v6-note-fts-rowid-index` 建的索引：本机 41ms → 19ms，「Swift」35ms → 21ms，「trigram」34ms → 21ms。

## 已知风险（未修）

- 升级到带 `v5-review-note-tags` 迁移的版本后，第一次启动会清空并重建 Note 索引（为了把 front matter 的 `tags` 读进来），1 万篇约 14 秒，这段时间列表是空的。之后的启动不受影响。
- **首次打开大 Vault 时，列表要等全部建完索引才出现**（1 万篇约 15 秒）。剩下的耗时大约 40% 是每个文件的 `NSFileCoordinator` 读取，30% 是每篇单独提交 SQLite 事务（FTS5 flush + WAL）。批量提交可以再省大约三分之一。
- **按标题排序**的 All notes 列表每次重新加载约 150ms（拼音比较 1 万次），在 worker 上执行，但每次改动后 `reloadLists` 都会再算一遍。可以缓存排序键。
- **WebKit 辅助进程**：预览 `WKWebView` 会带出 GPU、Networking、WebContent 三个进程，用过预览后共约 48MB（dev App 刚启动、预览还没内容时约 22MB）。现在要第一次打开预览才创建，但创建后就一直留着。Activity Monitor 默认不把它们算进 Folio。
- **打开 Note 后空闲内存在 80MB 上下**：切换 25 篇后 80–81MB，再多切换还会因为各种缓存涨几 MB。剩下的主要是系统和 SwiftUI 的基线、编辑器的排版和绘制，见上面「空闲内存」。
- CI 的 runner 比 M2 慢约 3 倍：修复前「全文搜索」在本机 41ms，在 CI 上 137ms，超过了 100ms。修复后本机最慢的查询约 23ms（1–2 个字的 `LIKE`），按 3 倍估算 CI 上约 70–80ms，余量不大；如果 CI 上再超时，先看 runner 是否偏慢，再考虑优化 `LIKE` 回退（目前要扫一遍所有正文）。

## Signpost

App 里埋了 Points of Interest signpost（`App/Shared/Signposts.swift`，subsystem `io.github.cryptowizard0.folio`），在 Instruments 的 App Launch 和 Time Profiler 模板的「Points of Interest」轨道里可以直接读出时长：

| Signpost | 类型 | 起点 → 终点 |
|---|---|---|
| `Launch to editable` | 区间 | `FolioApp` 创建 → Vault 打开、列表显示出来，可以点选 Note 或按 ⌘N。另有一个 `Ready to edit` 事件标在终点，备注是从进程启动算起的毫秒数 |
| `Launch step` | 事件 | 启动过程中的几个点（`FolioApp init`、`window task: launch()`、`opening Vault`、`Vault opened`），备注是从进程启动算起的毫秒数，用来分解冷启动 |
| `Create preview web view` | 区间 | 第一次显示预览时创建 `WKWebView` |
| `Switch Note` | 区间 | 在列表里点选 Note → 这篇 Note 的正文进入编辑器（编辑 / 分栏模式），或在预览里渲染完成（预览模式）。备注写着是哪一个。只有被点选的那篇显示出来才算结束：上一篇的重新加载、迟到的预览渲染都不会提前结束它；被下一次点选打断的标为 `superseded` |
| `Preview render` | 区间 | 每次预览刷新：Markdown → HTML → 页面更新完成 |

没在录制时 signpost 几乎没有开销。不用 Instruments 也能看：`/usr/bin/log stream --signpost --predicate 'subsystem == "io.github.cryptowizard0.folio"'`（注意 zsh 自带一个 `log` 命令，要写全路径）。在 dev 构建、200 篇的测试 Vault 上：`Launch to editable` 92ms，进程启动到列表就绪 249ms。

安装包：CI 每次都会打 Release、universal 的 `Folio.app`，量大小写进 job summary，超过 25MB（按 25,000,000 字节算）就让 CI 失败。

上限原为 15MB。#16 把非沙盒的 `folio` CLI 打进 `Folio.app/Contents/MacOS/folio` 后，CI 实测 universal Release 包为 19.8MB：CLI 静态链接了自己的一份 FolioCore、FolioReader、GRDB 和 ZIPFoundation（strip 后单架构约 5.6MB）。spec 曾建议先评估把 FolioKit 改成 App 与 CLI 共用的动态框架来压缩体积；这次决定不做，直接按实测值把上限调到 25MB，留约 5MB 余量。以后若要压回 15MB 以内，共用动态框架仍是首选做法。
