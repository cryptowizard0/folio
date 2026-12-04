import Foundation
import Testing
import FolioCore

@Suite("Notebook")
struct NotebookTests {
    @Test("Notebook 列表里 Inbox 在最前，其余按拼音排序")
    func inboxComesFirstAndTheRestSortByPinyin() throws {
        let t = try TestVault()
        for name in ["张三", "apple", "读书笔记", "阿里", "工作", "10 月", "9 月", "Zebra"] {
            try t.mkdir("Notebooks/\(name)")
        }

        let names = try t.vault.notebooks().map(\.name)

        #expect(names == ["收件箱", "9 月", "10 月", "阿里", "读书笔记", "工作", "张三", "apple", "Zebra"])
        #expect(try t.vault.notebooks().first?.isInbox == true)
    }

    @Test("Notebook 只有一层：子文件夹和散落在 Notebooks 根目录的 Note 不算 Notebook")
    func onlyTopLevelFoldersAreNotebooks() throws {
        let t = try TestVault()
        try t.write("Notebooks/读书笔记/2026/年度书单.md", "x")
        try t.write("Notebooks/散落的笔记.md", "x")
        try t.mkdir("Notebooks/.hidden")

        let names = try t.vault.notebooks().map(\.name)

        #expect(names == ["收件箱", "读书笔记"])
    }

    @Test("Inbox 在外部被删后仍然列在最前")
    func inboxIsListedEvenAfterExternalDeletion() throws {
        let t = try TestVault()
        try t.remove("Notebooks/收件箱")

        #expect(try t.vault.notebooks().map(\.name) == ["收件箱"])
    }
}
