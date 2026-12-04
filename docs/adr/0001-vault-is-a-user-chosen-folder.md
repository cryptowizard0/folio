# Vault 是用户自选的普通文件夹，不用 App 自己的 iCloud 容器

用户没有 Apple Developer 付费账号，也暂时不打算开，而 App 专属的 iCloud 容器只有付费账号才能开通。所以 Vault 改为用户首次启动时选定的一个普通文件夹（默认建议 `iCloud Drive/Folio`），App 保存它的 security-scoped bookmark，同步完全交给系统的 iCloud Drive，App 本身不含任何同步逻辑。这和 Obsidian 的做法一样，也正好满足「Vault 在 Finder 和『文件』App 中可见、可被其他编辑器修改」的要求。

## Considered Options

- **App 专属 iCloud 容器 + `NSMetadataQuery` + `NSUbiquitousKeyValueStore`**：最初的方案。同步状态、下载状态都有现成接口，但需要付费账号，而且文件夹默认对其他 App 不可见。以后即使开了账号，也不打算切回去：切换需要迁移用户数据，收益只是少写一些监听代码。

## Consequences

- 文件变化只能靠 `NSFilePresenter` 加定期比对修改时间来发现，`NSMetadataQuery` 对容器以外的文件夹不起作用。
- 没有 `NSUbiquitousKeyValueStore`：需要跨设备同步的状态（置顶、阅读位置）一律以文件形式存进 Vault 的 `.folio/`，其余偏好只存在本机。
- iOS 端以后也走「选择文件夹」的方式，不需要额外的 iCloud 权限。
