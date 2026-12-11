# App 里只做轻量 AI，重度任务交给外部 Agent 通过 CLI 完成

Folio 的定位是轻量的笔记和阅读软件，所以 App 里的 AI 只通过 API 直连模型，每次只处理用户手动触发时的**当前这一篇 Note**（可以附带标出的选中文字）。结果显示在侧栏，经用户确认后可以插入到这篇 **Note**，或者替换选中的文字。凡是需要看多篇 **Note**，或者需要由模型自己决定下一步（调用工具、检索、再读更多内容）的任务（整理 **Notebook**、跨 **Note** 总结、找 **Note** 之间的联系），都交给 **Agent**（Claude Code、Codex 等）。Folio 在这方面要做的，是让 `folio` CLI 和 Skill 足够好用；CLI 本身不调用模型。

## Considered Options

- **在 App 里嵌入 Agent**（作为子进程运行 Claude Code、Codex，或者走 Agent Client Protocol）：沙盒 App 启动的子进程会继承沙盒，既读不到 **Agent** 自己的配置，也拿不到 **Vault** 的 security-scoped bookmark。没有付费开发者账号，又做不了不带沙盒的 helper（见 ADR-0001、0002）。何况 **Agent** 本来就能通过 CLI 操作 **Vault**。
- **在 App 里自己做 Agent**（API 加工具调用循环，配上插件宿主和按权限分级的插件接口）：技术上可行，但这等于再做一个 Agent 产品。功能和现有 **Agent** 重叠，迭代速度也永远赶不上它们。插件框架是为这条路线设计的，轻量 AI 用不上，所以一起放弃。

## Consequences

- App 里的 AI **不做**：工具调用循环、跨 **Note** 的检索和问答、移动/重命名/删除 **Note**、后台自动运行、向量索引、插件框架。新需求按一条规则归属：需要看多篇 **Note**，或者需要由模型自己决定下一步的，交给 **Agent**；App 这边对应的工作是给 CLI 补能力。用户自己发起的多轮追问不算「多步」。
- 只有用户手动触发的那一次请求里的内容（当前 **Note** 的 **Title** 与正文，选中的文字只用来标出重点；不含 front matter 和本地 **Attachment** 图片）会发给模型服务商，App 不会在后台上传 **Vault** 里的任何内容。
- **Agent** 唯一的入口是 `folio` CLI 加 Skill，不为 **Agent** 提供 App 的进程间通信。以后如果要支持不能运行 shell 的 **Agent**，只把同一组 CLI 命令包装成 MCP，不另开一套接口。
- 找 **Note** 之间联系等面向 **Agent** 的增强能力放在 CLI 层，基于本地文本特征或本地索引实现，不调用模型。**Note** 之间的链接（`[[Title]]`）暂不支持，等知识图谱的需求想清楚再说。
- 模型接入层（各家 Provider：Anthropic，以及 OpenAI 兼容协议）放在 `FolioKit` 的 `FolioAI` target，只依赖 Foundation，遵守 `FolioKit` 不依赖 AppKit/UIKit 的约定。本地模型：把 OpenAI 兼容协议的 base URL 指向 `localhost` 即可使用（ATS 默认豁免 `localhost` 和 IP 地址），但第一版不做专门的界面和测试，也不为任意局域网明文 HTTP 添加 ATS 例外。App 沿用 `project.yml` 中已有的 `com.apple.security.network.client` 权限。
- API key 只保存在本机沙盒容器的受保护文件中，不同步、永远不写进 **Vault**；暂不用 Keychain，原因见 [docs/ai.md](../ai.md) §3.6。App 里的 AI 和 **Agent** 各自配置各自的模型。
