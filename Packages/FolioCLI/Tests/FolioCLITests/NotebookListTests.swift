import Foundation
import Testing

@Suite("folio notebook list")
struct NotebookListTests {
    @Test("列出全部 Notebook：Inbox 置顶，其余按拼音排序；--json 时 stdout 只有 JSON")
    func listsNotebooks() throws {
        let s = try CLISandbox()
        for name in ["读书", "工作", "Archive"] {
            try FileManager.default.createDirectory(at: s.url("Notebooks/\(name)"), withIntermediateDirectories: true)
        }

        let r = try s.run("notebook", "list", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let names = try r.json()["notebooks"].array.map { $0["name"].string }
        #expect(names == ["收件箱", "读书", "工作", "Archive"])
        #expect(try r.json()["notebooks"][0]["isInbox"] == true)
        #expect(try r.json()["notebooks"][1]["isInbox"] == false)
    }

    @Test("人类可读输出每行一个 Notebook")
    func humanReadable() throws {
        let s = try CLISandbox()
        try FileManager.default.createDirectory(at: s.url("Notebooks/工作"), withIntermediateDirectories: true)

        let r = try s.run("notebook", "list")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout == "收件箱\n工作\n")
    }
}
