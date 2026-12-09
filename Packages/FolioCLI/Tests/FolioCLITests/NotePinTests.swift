import Foundation
import Testing

@Suite("folio note pin / unpin")
struct NotePinTests {
    static let id = "Notebooks/工作/周报.md"

    private func sandbox() throws -> CLISandbox {
        let s = try CLISandbox()
        try s.write(Self.id, "旧的", modified: CLISandbox.date("2026-11-01 09:00"))
        try s.write("Notebooks/工作/新的.md", "新的", modified: CLISandbox.date("2026-11-04 09:00"))
        return s
    }

    @Test("pin 让 Note 排到列表最前，不改 Note 文件和修改时间；unpin 恢复")
    func pinAndUnpin() throws {
        let s = try sandbox()

        let pin = try s.run("note", "pin", Self.id, "--json")
        let pinned = try s.run("note", "list", "--json").json()
        let unpin = try s.run("note", "unpin", Self.id, "--json")
        let unpinned = try s.run("note", "list", "--json").json()

        #expect(pin.exitCode == 0, "\(pin)")
        #expect(try pin.json()["pinned"] == true)
        #expect(try pin.json()["id"] == .string(Self.id))
        #expect(pinned["notes"].array.compactMap { $0["title"].string } == ["周报", "新的"])
        #expect(pinned["notes"][0]["pinned"] == true)
        #expect(pinned["notes"][0]["modified"] == "2026-11-01T09:00:00Z")
        #expect(try s.read(Self.id) == "旧的")
        #expect(unpin.exitCode == 0, "\(unpin)")
        #expect(try unpin.json()["pinned"] == false)
        #expect(unpinned["notes"].array.compactMap { $0["title"].string } == ["新的", "周报"])
    }

    @Test("重复 pin 不出错；--notebook + --title 也能定位")
    func idempotentAndByTitle() throws {
        let s = try sandbox()

        try s.run("note", "pin", Self.id)
        let again = try s.run("note", "pin", "--notebook", "工作", "--title", "周报")

        #expect(again.exitCode == 0, "\(again)")
        #expect(again.stdout == "Pinned \(Self.id)\n")
    }

    @Test("Note 不存在：not_found（退出码 3），不写 pins.json")
    func missingNote() throws {
        let s = try sandbox()

        let r = try s.run("note", "pin", "Notebooks/工作/没有.md", "--json")

        #expect(r.exitCode == 3, "\(r)")
        #expect(!s.exists(".folio/pins.json"))
    }
}
