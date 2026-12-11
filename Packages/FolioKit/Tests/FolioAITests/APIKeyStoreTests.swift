import Foundation
import Testing
import FolioAI

@Suite("密钥存储：每个 Provider 一个受保护的本机文件")
struct APIKeyStoreTests {
    let directory: URL
    let store: FileAPIKeyStore

    init() {
        directory = FileManager.default.temporaryDirectory.appending(path: "APIKeyStoreTests-\(UUID().uuidString)/AI Keys")
        store = FileAPIKeyStore(directory: directory)
    }

    @Test("存进去的 key 按 Provider 的 id 读回来，各 Provider 互不影响")
    func roundTrip() throws {
        let (anthropic, deepSeek) = (UUID(), UUID())

        try store.setKey("sk-ant-123", for: anthropic)
        try store.setKey("sk-deepseek-456", for: deepSeek)

        #expect(try store.key(for: anthropic) == "sk-ant-123")
        #expect(try store.key(for: deepSeek) == "sk-deepseek-456")
        #expect(try store.key(for: UUID()) == nil)
    }

    @Test("再存一次会覆盖旧的 key")
    func overwrite() throws {
        let id = UUID()
        try store.setKey("old", for: id)

        try store.setKey("new", for: id)

        #expect(try store.key(for: id) == "new")
    }

    @Test("粘贴时带上的首尾空白和换行被去掉；存空 key 等于删除")
    func trimsAndEmptyRemoves() throws {
        let id = UUID()
        try store.setKey("  sk-ant-123\n", for: id)
        #expect(try store.key(for: id) == "sk-ant-123")

        try store.setKey(" \n", for: id)

        #expect(try store.key(for: id) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test("删除 key 会删掉文件；删除不存在的 key 不报错")
    func remove() throws {
        let id = UUID()
        try store.setKey("sk-ant-123", for: id)

        try store.removeKey(for: id)
        try store.removeKey(for: UUID())

        #expect(try store.key(for: id) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test("密钥文件权限是 0600，目录是 0700，都标为不备份")
    func protection() throws {
        let id = UUID()
        try store.setKey("sk-ant-123", for: id)
        try store.setKey("sk-ant-456", for: id) // the replacement keeps the protection

        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try #require(files.first)
        #expect(files.count == 1)
        #expect(try permissions(of: file) == 0o600)
        #expect(try permissions(of: directory) == 0o700)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    private func permissions(of url: URL) throws -> Int {
        try (FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }
}
