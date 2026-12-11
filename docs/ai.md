# Folio AI 方案

> App 里只做轻量 AI，重度任务交给外部 Agent 通过 `folio` CLI 完成。决策和取舍见 [ADR-0003](adr/0003-light-ai-in-app-agents-via-cli.md)；术语以 [GLOSSARY.md](../GLOSSARY.md) 为准。

---

## 1. 目标与边界

| 想做的事 | 谁来做 | 理由 |
|---|---|---|
| 总结、解释、追问当前这篇 Note | App 里的轻量 AI | 只涉及一篇 Note，每一步都由用户发起 |
| 总结最近的 Note、跨 Note 总结 | Agent | 要看多篇 Note |
| 找 Note 之间的联系 | Agent | 要先检索再判断，由模型决定下一步 |
| 整理（收件箱分类、移动、重命名、合并） | Agent | 要看多篇 Note，由模型决定下一步 |

**新需求按一条规则归属**：需要看多篇 Note，或者需要由模型自己决定下一步（调用工具、检索、再读更多内容）的，交给 Agent；App 这边对应的工作是给 CLI 补能力。用户自己发起的多轮追问不算「多步」。

App 里的 AI **不做**：工具调用循环、跨 Note 的检索和问答、移动/重命名/删除 Note、后台自动运行、向量索引、插件框架。

---

## 2. 总体架构：一个内核，两个入口

```
              ┌──────────── 用户 ───────────┐
              ▼                             ▼
   ┌─ Folio.app（沙盒）────────┐   ┌─ 外部 Agent（Claude Code、Codex…）─┐
   │ 编辑器、阅读器              │   │ 整理、跨 Note 总结、找联系            │
   │ AI 侧栏 ── AIStore          │   │            │ 按 Skill 的指引       │
   │   └ FolioAI（模型接入层）    │   │            ▼                       │
   │       └ HTTPS → 模型服务商   │   │  folio CLI（非沙盒，不调用模型）      │
   └────────┬───────────────────┘   └────────────┬──────────────────────┘
            │                                     │
            ▼                                     ▼
   ┌─ FolioCore：Vault 的全部规则（Title、移动、Trash、冲突保护、索引）─────┐
   └──────────────────────────────────────────────────────────────────┘
                     Vault：普通 Markdown 文件 + iCloud Drive
```

- **领域规则只写在 FolioCore 里一处**。App 和 CLI 都只是入口，所以 Agent 能做什么，取决于 CLI 暴露了多少 FolioCore 的能力。
- **两个入口互不通信**（ADR-0002）。App 和 Agent 之间只通过 Vault 里的文件交换结果；并发冲突由现有的 `--if-match` 和 Conflict copy 处理。

---

## 3. App 里的轻量 AI

### 3.1 模块划分

| 模块 | 位置 | 职责 | 依赖 |
|---|---|---|---|
| `FolioAI` | FolioKit 新增的 target | 模型接入层：Provider 协议、各家实现、SSE 流式解析 | 只依赖 Foundation |
| `AIStore` | `App/Shared/AIStore.swift` | 侧栏的粘合层：把 **Note** 文本、选区、下载状态、View mode 和所选 Provider 交给 FolioAI 的 `Conversation`（侧栏逻辑都在那里），并按 **Note** 的生命周期取消、清空 | FolioAI、AppStore |
| 密钥存储、Provider 列表 | `FolioAI`（`APIKeyStore`、`ProviderSettings`）；App 侧的可观察包装是 `App/Shared/AIConfiguration.swift` | 在沙盒容器本机受保护文件中读写各 Provider 的 API key；Provider 条目和全局默认存 UserDefaults。放在 FolioAI 里是为了能被单测覆盖 | Foundation |
| AI 侧栏视图 | `App/Shared/AISidebarView.swift`；回复的 WebView 是 `App/macOS/AIReplyView.swift` + `Resources/Preview/ai.html` | 用 `.inspector` 实现的右侧栏，显示 Markdown 结果和对话 | AIStore、FolioEditor |
| 设置页 | `App/macOS/SettingsView.swift` 的「AI」标签（`AISettingsView.swift`） | 管理 Provider 列表、填模型 ID、选全局默认 Provider + 模型、测试连接、保存密钥 | FolioAI、AIConfiguration |

`FolioAI` 不依赖 `FolioCore`：各家 Provider 只处理文本，不认识 **Note**。侧栏的 `Conversation` 拿到的也只是一份纯文本的 **Note** 上下文（`NoteContext`：Title、**Notebook** 名称、正文）和选区，不碰 Vault 里的文件。从打开的 **Note** 取出这些文本、跟着 **Note** 的生命周期取消和清空，放在 App 层的 `AIStore` 里。

### 3.2 FolioAI：模型接入层

```swift
public protocol LLMProvider: Sendable {
    func stream(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error>
}

public struct ChatRequest: Sendable {
    public var model: String
    public var system: String
    public var messages: [ChatMessage]      // .user / .assistant，纯文本
    public var maxTokens: Int?              // nil 时由具体 Provider 决定是否填默认值
}

public enum ChatEvent: Sendable {
    case textDelta(String)
    case done(StopReason, Usage?)           // StopReason：正常结束 / 达到 maxTokens / 被拒绝
}

public enum LLMError: Error {
    case unauthorized, rateLimited(retryAfter: TimeInterval?), contextTooLong,
         invalidResponse(String), network(URLError), server(status: Int, message: String)
}
```

| 实现 | 覆盖范围 | 协议与配置项 |
|---|---|---|
| `AnthropicProvider` | Claude 系列 | Messages API（SSE）；API key、模型 ID；`maxTokens` 为 `nil` 时填安全默认值 |
| `OpenAICompatibleProvider` | OpenAI、DeepSeek、Kimi、OpenRouter 等；以后的本地模型（Ollama、LM Studio）也走这个 | `/v1/chat/completions`（SSE）；base URL、API key（可为空）、模型 ID |

- **兼容性约定**：
  - `OpenAICompatibleProvider` 仅在显式提供 `maxTokens` 时发送该字段，且默认不强制附加 `stream_options: {"include_usage": true}`（避免部分兼容网关返回 400）。
  - 第一版不展示思考过程：解析 SSE 时显式忽略 Anthropic `thinking` block 和 OpenAI 兼容端的 `reasoning_content` 字段，避免报错或混入正文。
  - 设置页支持维护多个 Provider 条目（每条有独立 `id`、名称、类型、base URL、默认模型 ID），模型列表从服务商动态获取（OpenAI 兼容端 `GET {base URL}/models`，Anthropic `GET /v1/models` 并翻页；只发凭据、不发 Note 内容；只缓存在内存里，条目的 key、base URL 或类型变了就作废；设置页选中条目或保存时获取，另有「刷新」，侧栏打开模型菜单时获取；新条目第一次取到列表时若未填默认模型就填第一个），也可以手动输入模型 ID，当前配置或选中的模型总会出现在菜单里，并提供「测试连接」按钮。
  - **一次请求用哪个模型**：设置页选一个全局默认（Provider + 模型）；侧栏顶部有选择器可以临时切换，从下一条消息起生效，已有的对话历史保留并发给新模型。
- **取消**：取消调用方的 `Task`，就会终止这个流和底下的 `URLSession` 请求，并以标准 `CancellationError` 结束。
- **测试**：HTTP 传输层可以注入。单测回放录好的 SSE 响应，不需要联网；各家的错误码都映射到 `LLMError`，畸形 SSE/JSON 映射为 `invalidResponse`。
- **不预留**工具调用、结构化输出和 embedding 的接口。ADR-0003 已经排除了这些用途，接口保持最小。

### 3.3 上下文、动作与界面

每次请求的上下文都是**当前这篇 Note（Title + 正文）**；有选中文字时额外标出选区，告诉模型重点在哪。选区本来就是这篇 **Note** 的一部分，所以带上全文不越过「只发当前这一篇」的边界，模型也不用脱离上下文去猜。

- 正文从 `AppStore.body` 读，不读磁盘，这样还没保存的编辑也会算进去。`AppStore.body` 已经剥离了 YAML front matter，本地 **Attachment** 图片也不上传。
- 因为 **Title** 是文件名、不在 `AppStore.body` 里，拼装请求时一并带上 `titleDraft`（以及所属 **Notebook** 名称），避免模型丢失标题语义。
- **View mode 边界**：第一版只在有编辑器的模式（Edit / Split）里读取选中文字；Preview 模式下（正文渲染在 `WKWebView` 中）没有选区，「解释选中文字」置灰（后续如有需要再补从 `WKWebView` 读取选区）。
- **超长处理**：超出模型上下文时，**不自动分块**（分块总结属于多步任务，归 Agent）。「总结」「自由提问」首轮触发 `contextTooLong` 时提示「这篇 Note 太长」；「解释选中文字」首轮触发时自动改用「Title + 选区」重试一次，并在侧栏注明「正文过长，只用了选中的文字」（这是固定的退路，不由模型决定，不违反第 1 节的规则）。多轮对话累积触发时提示「对话过长，请清空后重试」。

第一版有三个入口，每个入口就是一段 system prompt 加用户的第一条消息。不管从哪个入口开始，结果都是一段对话，可以接着追问，没有单独的「追问」动作：

| 入口 | 可用条件 | 第一条消息 |
|---|---|---|
| 总结 | 打开了 **Note** | 固定的总结指令 |
| 解释选中文字 | Edit / Split 模式且有选区，否则置灰 | 固定的解释指令 + 标出的选区 |
| 自由提问 | 打开了 **Note** | 用户在输入框里写的问题 |

- **不可用的情况**：**Note** 还在从 iCloud 下载时，三个入口都置灰；正文为空或只有空白时，「总结」「解释选中文字」置灰，「自由提问」可用。
- **进行中的请求**：流式输出期间，三个入口和追问的发送按钮都禁用，只留「停止」。停止后已经收到的部分留在对话里，并标为「已停止」。
- **回复语言**：由 system prompt 约定。「自由提问」和追问用用户提问的语言回答；「总结」「解释选中文字」用 **Note** 正文的主要语言回答。第一版不提供设置项。

- **侧栏 Markdown 渲染**：侧栏单独用一个轻量 `WKWebView`，复用 `FolioEditor` 的 `MarkdownRenderer.html` 和预览的 CSS（代码块、表格、标题、多级列表都能正确显示）；流式输出期间最多约每 100ms 刷新一次。不复用正文预览的那个实例。（`FolioEditor` 目前只输出 HTML，没有可复用的 AST 渲染器；自己写原生渲染器的代价太大。）这个 WebView **禁止一切网络加载**：用 CSP 禁止远程资源，模型输出里的远程图片只显示 alt 文字或链接，以免 App 在用户不知情时向第三方发请求；点链接用系统浏览器打开。
- **布局与显隐**：主窗口已是三栏 `NavigationSplitView`（最小宽 760pt），`.inspector` 设合理宽度（约 300–360pt）；切换到 **Bookshelf**、**Trash** 或没有打开 **Note** 时自动收起并禁用入口。

### 3.4 回写（第二期）

- 侧栏里的结果可以**插入到光标处**、**追加到末尾**，或者**替换选中的文字**（同时始终提供一键「复制」）。不单独提供「改写整篇」：全选后「替换选中的文字」就是整篇改写，同样受撤销栈和选区失效保护约束。
- 回写必须走 `MarkdownTextView` 的编辑接口（`shouldChangeText` / `textStorage` / `didChangeText`），**不能**通过改 `AppStore.body` 递增 `bodyLoadToken` 触发重载（后者会清空 `undoManager`）。这样既保留 ⌘Z 撤销栈和增量高亮，也不会和 1 秒自动保存冲突产生 **Conflict copy**。
- **选区失效保护**：发起请求时记录选区快照；若等待流式输出期间用户编辑了正文导致选区偏移，自动禁用「替换选中的文字」，保留「插入到光标处 / 追加到末尾 / 复制」。
- 每次回写都由用户点击触发，模型不能自己写。

### 3.5 一次请求的流程与生命周期

```
用户点「总结」
  → AIStore 从 AppStore 取 Title、Notebook 和 body 快照，拼出 ChatRequest
  → 从本机密钥存储读该 Provider 的 key，构造 Provider
  → provider.stream(request)
  → 收到 textDelta 就追加到侧栏，收到 done 就结束
  → （第二期）用户点「插入」→ 通过编辑器命令通道写入 MarkdownTextView
切换 Note / 切到 Bookshelf 或 Trash / 关闭 Note → 取消进行中的请求，并清空内存中的侧栏对话（防止串台或误回写）
关闭侧栏 → 只取消进行中的请求，保留对话；重新打开侧栏可以接着聊
点「清空」 → 取消进行中的请求，并清空对话
```

同一篇 **Note** 的多轮对话期间，沿用首轮发送时的正文快照（保持服务端 prompt cache 有效且避免上下文静默跳变）；若期间正文被修改，在侧栏轻提示「正文已修改，可清空重新开始」。

### 3.6 数据存放

| 数据 | 存放位置 | 同步 |
|---|---|---|
| API key | App 沙盒容器内 `Application Support` 受保护文件（`0600` 权限，排除备份） | 不同步，永远不进 **Vault** |
| Provider 列表、默认模型 | 本机 UserDefaults | 不同步 |
| 侧栏对话记录 | 只在内存，切换或关闭 **Note**、点「清空」即清空；只关侧栏不清空 | — |
| Vault | 第一版**不改** **Vault** 的结构 | — |

- **为什么不用 macOS Keychain**：没有付费开发者账号时，`Folio.app` 使用 ad-hoc 签名（`CODE_SIGN_IDENTITY: "-"`），既没有使用 Data Protection Keychain 所需的 Team ID / entitlement，也会因为每次重编或发版后 `cdhash` 变化导致传统 Login Keychain 反复弹出授权密码框。所以现阶段把密钥存在沙盒容器内的本机受保护文件里。密钥读写封装在单独的存储接口后，未来若启用付费证书签名，可以无痛切到 Keychain。
- 网络权限：`project.yml` 已启用 `com.apple.security.network.client`（实现时更新该处关于「不发网络请求」的注释即可）。模型服务商走 HTTPS；本地模型把 base URL 指向 `localhost` / `127.0.0.1` 即可使用（ATS 默认豁免），但第一版不做专门的界面和测试，也不为任意局域网明文 HTTP 添加 ATS 例外。

---

## 4. Agent 友好：CLI 和 Skill

### 4.1 现状

CLI 已经具备 Agent 友好的几个要素：所有命令都支持 `--json` 输出，退出码有规范，错误里带 `hint`，写入有 `--if-match` 乐观锁，危险操作有 `--dry-run`，长 **Note** 可以按大纲或行号读取，Skill 按任务拆成几份工作流文档。

### 4.2 要补的命令

围绕「总结、找联系、整理」三件事，CLI 都不调用模型：

| 优先级 | 命令 | 作用 | 服务哪件事 |
|---|---|---|---|
| P0 | `folio note related <id> [--limit n]` | 基于本地文本特征/索引找和这篇相似的 **Note**，返回候选、相关度和相似片段 | 找联系 |
| P0 | `folio note list --modified-since <7d \| YYYY-MM-DD> [--modified-before …]` | 按修改时间区间筛选（相对时长按当前时间向前推算，日期按本机时区零点解析） | 总结（比如「这周 / 上个月写了什么」） |
| P0 | `folio note mget <id> <id> … [--outline] [--max-chars n]` | 一次读多篇，不用每篇单独启动进程；独立子命令以保持 `note get` 单篇 JSON 契约不变 | 总结、找联系 |
| P1 | `folio book text <id> [--chapter n]` | 把 EPUB 或 PDF 提取成纯文本 | 总结读过的书 |
| P2 | `folio://open?id=…` URL scheme，加上 App 里「复制 Note id」 | App 和 Agent 互相引用对方看到的 **Note** | 衔接 |
| P2 | 整篇改写前把上一版存进本机目录（`~/Library/Application Support/folio-cli/history/<vault-hash>/`），设有效期 | Agent 改坏了可以撤销，且不污染 **Vault** 的 iCloud 同步 | 安全 |
| P3 | `folio mcp` | 把同一组命令包装成 MCP，供不能运行 shell 的 Agent 使用 | 覆盖面 |

实现时的几个设计约束（细则落在各自 issue）：
- **`related` 不要硬套现有 `trigram` FTS5**：现有 `note_fts` 使用 `trigram` 分词器，无法索引 3 字符以下的词（中文大量核心词是 2 个字，退化为 `LIKE` 会全表扫描）。实现时应评估 `NLTokenizer` 分词 + 本地词频/BM25 或轻量词项索引，保证中文召回与速度。
- **`mget` 的输出与部分失败语义**：`folio note get <id> --json` 保持扁平单对象契约不动；`mget` 固定返回 `{notes: [...], errors: [...]}`，支持 `--outline` / `--max-chars` 防止撑爆 Agent 上下文（不支持 `--lines` / `--title`）。单篇失败（如 `not_found` 或 iCloud `not_downloaded`）记录在 `errors` 中，不中断其余 **Note** 的读取。`errors` 的每一项沿用现有错误对象的字段，再加上 `id`：`{id, code, message, hint?, …details}`，**Agent** 可以用解析 `note get` 失败的同一套方式来解析。退出码：全部成功为 0；部分失败用新增的 **10**（`partial`），stdout 仍输出完整的 `{notes, errors}`；全部失败时用第一个错误的退出码（和 `note get` 读这一篇失败时一样），stdout 仍输出 `{notes: [], errors}`。

### 4.3 Skill 要更新的

- 更新 `Skills/folio/SKILL.md` 的 frontmatter `description`，补充「总结最近笔记 / 跨笔记总结 / 找笔记之间的联系」等触发场景，确保外部 Agent 会自动加载该 Skill。
- 新增「总结」工作流：先用 `note list --modified-since`（可配 `--modified-before`）或 `search` 确定范围，再用 `note mget` 一次读多篇；长 **Note** 先 `--outline` 再按需分段读。
- 新增「找联系」工作流：先用 `related` 和 `search` 拿候选，再用 `mget` 精读；给出的结论必须带上 **Note** 的 id。
- 每加一个命令，同步更新 Skill 的 references。

---

## 5. 分期

| 期 | App 轻量 AI | Agent / CLI |
|---|---|---|
| 一 | FolioAI（Anthropic、OpenAI 兼容）、本机密钥存储、设置页、侧栏的总结/解释/对话（只读） | P0：`related`、`--modified-since` / `--modified-before`、`note mget`，更新 Skill 与触发描述 |
| 二 | 回写：插入、追加、替换选中的文字（经编辑器命令通道，支持撤销与选区失效保护） | P1：`book text` |
| 以后 | 看需求 | P2、P3 |

两条线互不依赖，可以并行。

---

## 6. 未决问题

1. 读书时能不能用 AI：在 **Book** 里选中文字后「解释」「总结」，按第 1 节的规则应该归 App，但涉及 `PDFReaderView` 与 `EPUBReaderView` 两套选区机制，暂放第二期以后再评估。
2. 对话记录要不要保存；如果保存到 **Vault**，需要单独写 ADR。
3. 要不要支持用户自定义动作（prompt 模板）；如果模板放进 **Vault** 的 `.folio/`，需要单独写 ADR。
4. **Note** 之间的链接（`[[Title]]`）暂不支持，等知识图谱的需求想清楚再说。
