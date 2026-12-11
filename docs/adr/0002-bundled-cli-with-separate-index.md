# CLI 随 App 一体分发，但以非沙盒进程独立索引运行

为了让 Agent 和终端用户安全地读写 **Vault**、`folio` CLI 直接内置在 `Folio.app/Contents/MacOS/folio`（连同 Skill 资源打包进 `Contents/Resources/Skills/folio/`），保证与 App 版本一致且开箱即用。但 `folio` 以非沙盒进程运行，维护各自独立的本地 SQLite 索引（`~/Library/Caches/folio-cli/Index/<hash>.sqlite`），并与运行中的 `Folio.app` 采用「外部编辑器」并发语义（不建 XPC/IPC 通道）。

## Considered Options

- **CLI 独立分发（不放进 `Folio.app`）**：能避免增加 `.app` 安装包体积，但用户需要额外维护 CLI 安装与升级，容易和 `Folio.app` 发生版本或索引 schema 漂移。改为一体分发；先以现有 15 MB 上限实测打包体积，若超限优先评估通过共享 `FolioKit` 动态库压缩，仍超出时再按实测值调整 CI 阈值。
- **与 `Folio.app` 共用同一份 SQLite 索引**：一方面 `Folio.app` 运行在 App Sandbox 内，非沙盒 CLI 读取其容器目录在 macOS 15 会触发 App Data TCC 权限拦截，而免费 Apple ID 也没有稳定的 App Group；另一方面，GUI 目前通过比对本地索引的 `modified` 与磁盘修改时间（`Vault.reconcile`）来发现外部改动，若 CLI 直接更新了同一份索引，GUI 的 `VaultWatcher` 会误判文件未变化，导致打开中的 **Note** 不刷新，甚至绕过未保存编辑的 **Conflict copy** 保护。
- **通过 XPC / 本地 IPC 让 CLI 委托运行中的 `Folio.app` 读写**：能拿到 GUI 内存里的未保存状态，但需要引入常驻通信协议、处理 App 未启动时的回退逻辑，且受限于 App Sandbox 与无付费签名。采用外部编辑器模型更简单：CLI 通过 `NSFileCoordinator` 写盘并提供 `--if-match` 乐观锁，若撞上 GUI 1 秒防抖内的未保存编辑，由 `Folio.app` 自动保留本地稿并将 CLI 的版本另存为 **Conflict copy**，双方均不丢数据。

## Consequences

- `Folio.app` 继续保留 App Sandbox；CLI 的 Xcode 目标（`FolioCLIMain`，产物名 `folio`）不附带 sandbox entitlement，可以接受任意路径参数（如 `--vault`、导入 **Book**、添加 **Attachment**）。
- macOS 默认的 APFS 不区分大小写，`Contents/MacOS/Folio` 和 `Contents/MacOS/folio` 会是同一个文件，所以 App 自己的可执行文件改名为 `FolioApp`（`EXECUTABLE_NAME`）；菜单栏、Dock、Finder 里显示的名字仍是 Folio。同理，CLI 的 Xcode 目标不能叫 `folio`：Xcode 按目标名放中间产物（`Folio.build/<配置>/<目标>.build`），`folio.build` 和 App 的 `Folio.build` 会是同一个目录，CLI 会编到 App 生成的源文件。所以目标和模块都叫 `FolioCLIMain`，只有产物名是 `folio`。
- CLI 首次在某个 **Vault** 上执行全局查询时会独立建立一次索引；单点读写命令只做局部索引更新，不扫全盘。CLI 对账时只上报未解决的 iCloud 冲突状态，不主动解决 `NSFileVersion` 冲突，避免与 `Folio.app` 各自生成重复的 **Conflict copy**。
- 因为跨进程并发成为常态，`NoteIndex` 必须配置 SQLite `busyMode` 且不对 `SQLITE_BUSY` 触发删库重建；`.folio/pins.json`、`.Trash/manifest.json`、`.folio/books/<id>.json` 以及带 `--if-match` 校验的 **Note** 写入需在单次 `NSFileCoordinator` 写协调块内原子完成；CLI 写入不走依赖旧索引 mtime 的 `keepUnreconciledExternalEdit`，新建文件需采用防覆盖原子落位以防多进程同名静默覆盖。
- CLI 无法直接读取沙盒内 `UserDefaults` 的 **Vault** 书签，由 `folio setup`（`Folio.app` 设置页提供一键复制命令）将路径写入 `~/.config/folio/config.json`，并通过软链同步安装 CLI 与各 Agent 目录下的 Skill，保证升级 `Folio.app` 后始终同版本。
- 唯一的例外是 `folio setup --copy`：给不跟随软链的 Agent 复制一份 Skill。复制件不随 `Folio.app` 升级，需要用户升级后重新运行 `folio setup --copy`；这是主动放弃「始终同版本」保证的选项，默认仍是软链。
- `folio note edit --append` 按行追加（FolioCore 的 `NoteEdit.appendLine`）：正文末尾没有换行时先补一个，追加的文本不以换行结尾时再补一个，所以追加的内容总是独占一行，Agent 不必自己处理分隔符。FolioCore 的 `NoteEdit.append` 仍是原样拼接，CLI 不用它。这一点写在 `folio note edit --help` 和 Skill 里。
- `FOLIO_TEST_ICLOUD_NOT_DOWNLOADED` / `FOLIO_TEST_ICLOUD_CONFLICTS` 两个测试钩子在 Release 版 `folio` 里同样生效：CI 会用同一套黑盒测试去跑 `Folio.app` 里的 Release 版 `folio`，若按 `#if DEBUG` 屏蔽，退出码 7 和 `status` 的 iCloud 计数就只能在 Debug 版上验证。钩子只改变「报告什么」（读 **Note** 报 `not_downloaded`、计数增加），从不改变写入什么，且只在 `CLIEnvironment.iCloudTestHooks` 一处读取。
- 同理，`FOLIO_TEST_NOW`（ISO 8601 时间）在 Release 版里也生效：它固定 CLI 眼中的「现在」，让 `note list --modified-since 7d` 这类相对时长的黑盒测试不随运行时间变化。它只改变查询报告哪些 **Note**，从不改变写入什么，且只在 `CLIEnvironment.clock` 一处读取。
