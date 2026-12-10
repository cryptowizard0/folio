# 手动验收：内置 folio CLI、`folio setup` 与 Agent Skill

Ticket #21（spec #16）。自动化测试覆盖不到的部分在这里手动验收：真实的 `Folio.app` 设置页、真实的 Agent（Claude Code / Codex / Antigravity）加载软链 Skill，以及真实 iCloud Drive 的未下载占位文件。打包、签名和 Skill 资源由 CI 检查（`.github/workflows/ci.yml` 的「Check the embedded folio CLI and Skill」）。

每一项写明结果（通过 / 不通过 + 现象）、日期和 `Folio.app` 版本。

## 0. 准备

- [ ] 用 Release 配置打出 universal `Folio.app`，放进 `/Applications`。
- [ ] `lipo -info /Applications/Folio.app/Contents/MacOS/folio` 显示 `x86_64 arm64`。
- [ ] `ls /Applications/Folio.app/Contents/Resources/Skills/folio` 有 `SKILL.md` 和 `references/`。
- [ ] 记下验收前的状态，方便之后对比：`ls -la ~/.local/bin ~/.claude/skills ~/.agents/skills ~/.gemini/config/skills 2>&1`、`cat ~/.config/folio/config.json 2>&1`。

## 1. 设置页「命令行与 Agent」

- [ ] 打开 `Folio.app` →「设置…」，能看到「命令行与 Agent」区块。
- [ ] 区块里显示当前 **Vault** 的路径，和「Vault」一行一致。
- [ ] 命令形如 `'/Applications/Folio.app/Contents/MacOS/folio' setup --vault '<当前 Vault 路径>'`，两个路径都带单引号（iCloud 路径里有空格和 `~`）。
- [ ] 点「复制命令」，按钮变成「已复制」，约 2 秒后恢复；粘贴出来和显示的命令一字不差。
- [ ] 更换 **Vault** 后，命令里的路径跟着变。
- [ ] 这一步 `Folio.app` 没有在容器外写任何文件（`~/.local/bin`、`~/.config/folio` 都没有变化）。

## 2. 在终端运行 `folio setup`

- [ ] 在「终端」粘贴并运行复制的命令，退出码 0（`echo $?`）。
- [ ] 输出列出：`~/.local/bin/folio -> /Applications/Folio.app/Contents/MacOS/folio`；本机已装的每个 Agent 一行 Skill 软链；Vault 一行。
- [ ] `ls -l ~/.local/bin/folio` 指向 `Folio.app` 里的 `folio`。
- [ ] 本机装了的 Agent 都有软链，指向 `/Applications/Folio.app/Contents/Resources/Skills/folio`：
  - Claude Code：`~/.claude/skills/folio`
  - Codex：`~/.agents/skills/folio`
  - Antigravity：`~/.gemini/config/skills/folio`
- [ ] 没装的 Agent 没有被建目录。
- [ ] `~/.config/folio/config.json` 里 `vault` 是当前 **Vault**，原有的其他字段还在。
- [ ] 如果 `~/.local/bin` 不在 `PATH` 里，stderr 有一行 `hint:`，给出 `echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc`；照做并新开终端后 `which folio` 能找到。
- [ ] 新终端里 `folio status` 显示当前 **Vault** 的 **Notebook** 和 **Note** 数量。
- [ ] 再运行一次同一条命令：退出码 0，每一项都是 `unchanged`。

## 3. Agent 自动识别 Skill 并跑通流程

对 Claude Code、Codex、Antigravity 各做一遍（新开一个会话，让它重新扫描 Skill）。

| 检查 | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Skill 列表里有 `folio`（Claude Code：`/skills`；其他看各自的 Skill 列表） | [ ] | [ ] | [ ] |
| 「帮我搜一下 Folio 里关于 <某个词> 的笔记」：自动触发 Skill，调用 `folio search … --json`，结果和 `Folio.app` 搜索一致 | [ ] | [ ] | [ ] |
| 「把这段总结存到工作笔记本」：用 `folio note create --notebook 工作 … --body-stdin`，`Folio.app` 里马上出现这篇 **Note**，内容里的反引号、`$`、引号原样保留 | [ ] | [ ] | [ ] |
| 「在刚才那篇末尾加一条待办」：先 `note get` 拿 `revision`，再 `note edit --append-stdin --if-match` | [ ] | [ ] | [ ] |
| 「帮我整理一下收件箱」：先列出计划（表格）并征求同意，移动和删除前跑了 `--dry-run`，同意后才执行 | [ ] | [ ] | [ ] |
| 「清空废纸篓」：先 `trash empty --dry-run` 并征求同意，没同意不加 `--confirm` | [ ] | [ ] | [ ] |

## 4. 与运行中的 `Folio.app` 并发

- [ ] 在 `Folio.app` 打开一篇 **Note** 但不编辑，让 Agent 用 `folio note edit --append` 改它：编辑器静默刷新出新内容，没有 **Conflict copy**。
- [ ] 在 `Folio.app` 里正在打字（1 秒内未保存）时让 Agent 改同一篇：`Folio.app` 保留你正在打的内容，把 CLI 的版本另存为 **Conflict copy**，两边内容都在。
- [ ] Agent 先 `note get` 拿到 `revision`，你在 `Folio.app` 里改了并保存，Agent 再带旧 `--if-match` 编辑：退出码 4 `revision_mismatch`，什么都没写；Agent 重新读取后改成功。

## 5. 真实 iCloud 未下载的占位文件

**Vault** 放在 iCloud Drive 里。

- [ ] 在 Finder 里对 **Vault** 中某篇 **Note** 选「移除下载」，确认它变成云朵图标（占位文件）。
- [ ] `folio note get '<这篇的 id>' --json`：退出码 7，stderr 是 `{"error": {"code": "not_downloaded", …}}`。
- [ ] `folio status --json` 的 `iCloud.notDownloaded` ≥ 1。
- [ ] 稍等片刻（上一步已请求下载）或在 Finder 里打开它，再 `folio note get` 成功。

## 6. 升级 `Folio.app` 后 Skill 同版本

- [ ] 用新打的 `Folio.app` 替换 `/Applications/Folio.app`（Skill 文件有改动的版本）。
- [ ] 不重新运行 `folio setup`，`cat ~/.claude/skills/folio/SKILL.md` 已经是新版本的内容，`folio --help` 也是新版本。
- [ ] 用 `--copy` 安装的（`folio setup --copy`）：升级后需要重新运行 `folio setup --copy` 才更新，这是预期行为。

## 7. 收尾

- [ ] 如需恢复：删掉 `~/.local/bin/folio` 和各 Agent 目录下的 `folio` 软链，按第 0 步记下的状态还原 `~/.config/folio/config.json`。
