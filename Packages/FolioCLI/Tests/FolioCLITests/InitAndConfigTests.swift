import Foundation
import Testing

@Suite("folio init 与 folio config")
struct InitAndConfigTests {
    @Test("folio init 在新目录建好 Vault 的目录结构和 Inbox，之后的命令可以直接用它")
    func initCreatesAVault() throws {
        let s = try CLISandbox(initializeVault: false)
        let target = s.base.appending(path: "New Vault", directoryHint: .isDirectory)

        let r = try s.run("init", target.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["path"] == .string(target.path))
        #expect(try r.json()["created"] == true)
        for directory in ["Notebooks/收件箱", "Attachments", "Books", ".folio", ".Trash"] {
            #expect(FileManager.default.fileExists(atPath: target.appending(path: directory).path), "\(directory)")
        }
        let list = try s.run("notebook", "list", "--json", "--vault", target.path)
        #expect(list.exitCode == 0, "\(list)")
    }

    @Test("对已有 Vault 再次 init 不改动任何东西，报告 created: false")
    func initIsIdempotent() throws {
        let s = try CLISandbox()
        try s.write("Notebooks/工作/周报.md", "本周")

        let r = try s.run("init", s.vault.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["created"] == false)
        #expect(try s.read("Notebooks/工作/周报.md") == "本周")
    }

    @Test("init 不改默认 Vault 配置")
    func initDoesNotTouchConfig() throws {
        let s = try CLISandbox(initializeVault: false)

        try s.run("init", s.vault.path)

        #expect(!FileManager.default.fileExists(atPath: s.configFile.path))
    }

    @Test("config set-vault 把 Vault 路径写进 ~/.config/folio/config.json，之后不带 --vault 的命令用它")
    func setVault() throws {
        let s = try CLISandbox()
        s.environment["FOLIO_VAULT"] = nil

        let r = try s.run("config", "set-vault", s.vault.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let config = try JSON(parsing: String(decoding: try Data(contentsOf: s.configFile), as: UTF8.self))
        #expect(config["vault"] == .string(s.vault.path))
        #expect(try s.run("notebook", "list").exitCode == 0)
    }

    @Test("config set-vault 保留配置文件里的其他字段")
    func setVaultKeepsOtherKeys() throws {
        let s = try CLISandbox()
        try s.write(s.configFile, #"{"vault": "/old", "skillDirs": ["~/.claude/skills"]}"#)

        try s.run("config", "set-vault", s.vault.path)

        let config = try JSON(parsing: String(decoding: try Data(contentsOf: s.configFile), as: UTF8.self))
        #expect(config["vault"] == .string(s.vault.path))
        #expect(config["skillDirs"][0] == "~/.claude/skills")
    }

    @Test("config set-vault 拒绝不是 Vault 的目录（vault_missing），不写配置")
    func setVaultRejectsNonVault() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("config", "set-vault", s.vault.path, "--json")

        #expect(r.exitCode == 6, "\(r)")
        #expect(r.errorCode == "vault_missing")
        #expect(!FileManager.default.fileExists(atPath: s.configFile.path))
    }

    @Test("config show 显示配置文件、各来源和最终采用的 Vault")
    func show() throws {
        let s = try CLISandbox()
        try s.write(s.configFile, #"{"vault": "/somewhere/else"}"#)

        let r = try s.run("config", "show", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let j = try r.json()
        #expect(j["configFile"] == .string(s.configFile.path))
        #expect(j["configVault"] == "/somewhere/else")
        #expect(j["environmentVault"] == .string(s.vault.path))
        #expect(j["vault"]["path"] == .string(s.vault.path))
        #expect(j["vault"]["source"] == "environment")
        #expect(j["vault"]["isVault"] == true)
        #expect(j["indexFile"].string?.hasPrefix(s.indexDirectory.path) == true)
    }

    @Test("config show 在 Vault 缺失时也能显示，只是标明 isVault: false")
    func showWithoutVault() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("config", "show", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["vault"]["isVault"] == false)
    }
}
