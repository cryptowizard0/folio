# Folio

Folio 是一个自用的 Markdown 笔记本 + 电子书阅读器。用户的全部数据都是普通文件，其他编辑器也可以同时读写。

## 存储

**Vault（资料库）**:
用户自己选定的一个文件夹，存放全部 **Notebook**、**Book**、**Attachment** 和 **Trash**。在 Finder 和「文件」App 里可见，其他编辑器也可以直接编辑其中的文件。
_Avoid_: Library, workspace, 仓库

**Attachment（附件）**:
粘贴或拖进 **Note** 的图片。整个 **Vault** 的 **Attachment** 放在同一处，不属于任何 **Notebook**，删除 **Note** 时不会随之删除。
_Avoid_: Asset, resource, 资源

## 笔记

**Notebook（笔记本）**:
**Vault** 里装 **Note** 的一个分组，只有一层，不能包含其他 **Notebook**。
_Avoid_: Folder, stack, 笔记本组, 子笔记本

**Note（笔记）**:
一篇 Markdown 文档，通常属于某个 **Notebook**；其他工具放在 **Notebook** 之外的 **Note** 只出现在 **All notes** 中。**Notebook** 里的子文件夹中的 **Note** 视为属于该 **Notebook**。
_Avoid_: Document, page, 文档

**All notes（全部笔记）**:
包含 **Vault** 中每一篇 **Note** 的视图，不是一个 **Notebook**。
_Avoid_: Everything, 所有笔记

**Inbox（收件箱）**:
固定的默认 **Notebook**，在 **All notes** 中新建的 **Note** 放在这里。不能删除或改名；在外部被删除后会自动重建。
_Avoid_: Default notebook, 默认笔记本

**Pinned（置顶）**:
**Note** 的一个标记，让它排在所在列表的最前面。置顶不算修改 **Note**，不改变它的修改时间。
_Avoid_: Starred, favorite, 收藏

**Title（标题）**:
**Note** 的名字，和它的文件名一一对应，与正文里的一级标题无关。同一 **Notebook** 中不允许两个 **Note** 的 **Title** 相同，新建或移动时遇到重名会自动加数字后缀。
_Avoid_: Filename, heading

**Untitled note（无标题笔记）**:
用户还没起名的 **Note**，**Title** 暂时用创建时间命名。

**View mode（视图模式）**:
查看一篇 **Note** 的方式：编辑（Edit）、预览（Preview）或分栏（Split）。新建的 **Note** 总是以编辑模式打开，打开已有的 **Note** 时沿用本机上次用的模式。
_Avoid_: Tab, 编辑状态

## 电子书

**Book（书）**:
导入 **Vault** 的一本 EPUB 或 PDF。导入时复制一份，内容相同的文件只算同一本 **Book**。
_Avoid_: Ebook, document, 电子书文件

**Bookshelf（书架）**:
展示全部 **Book** 的界面。
_Avoid_: Library, 书库

**Reading position（阅读位置）**:
某本 **Book** 上次读到的地方，跨设备同步。PDF 记页码，EPUB 记「第几章 + 章内百分比」。
_Avoid_: Progress, bookmark, 进度

**Currently reading（正在读）**:
打开过、且还没被标为 **Finished** 的 **Book**，按最后阅读时间排序。

**Finished（读完）**:
用户手动给 **Book** 打的标记，不根据 **Reading position** 自动判断。

## 外部工具

**Agent（外部 Agent）**:
用户在 Folio 之外运行的 AI 助手（Claude Code、Codex 等），通过 `folio` CLI 和 Skill 读写 **Vault**，不和 Folio App 直接通信。
_Avoid_: AI 助手, 机器人, bot

## 删除与冲突

**Trash（废纸篓）**:
**Vault** 中暂存被删除的 **Note**、**Notebook** 和 **Book** 的地方，30 天后自动清除，可以恢复到原来的位置。在其他编辑器里直接删除的文件不会进 **Trash**。
_Avoid_: Recycle bin, deleted items

**Conflict copy（冲突副本）**:
同一篇 **Note** 被两处同时修改时，没有被采用的那个版本另存成的独立 **Note**，**Title** 标明冲突时间。
_Avoid_: Duplicate, backup
