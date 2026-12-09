import Foundation
import Testing

/// The Vault discovery chain: --vault → FOLIO_VAULT → ~/.config/folio/config.json → iCloud Drive/Folio.
@Suite("Vault 发现链与防误初始化")
struct VaultDiscoveryTests {
    /// A second Vault next to the sandbox's, with one Notebook named `name` so runs show which Vault they used.
    private func makeVault(_ s: CLISandbox, _ folder: String, notebook name: String) throws -> URL {
        let url = s.base.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url.appending(path: "Notebooks/\(name)"), withIntermediateDirectories: true)
        return url
    }

    private func notebooks(_ r: CLIResult) throws -> [String?] {
        try r.json()["notebooks"].array.map { $0["name"].string }
    }

    private func writeConfig(_ s: CLISandbox, vault: String) throws {
        try s.write(s.configFile, #"{"vault": "\#(vault)"}"#)
    }

    @Test("--vault 优先于 FOLIO_VAULT、配置文件和默认位置")
    func flagWins() throws {
        let s = try CLISandbox()
        let flag = try makeVault(s, "FlagVault", notebook: "来自参数")
        let env = try makeVault(s, "EnvVault", notebook: "来自环境变量")
        let config = try makeVault(s, "ConfigVault", notebook: "来自配置")
        s.environment["FOLIO_VAULT"] = env.path
        try writeConfig(s, vault: config.path)

        let r = try s.run("notebook", "list", "--json", "--vault", flag.path)

        #expect(r.exitCode == 0, "\(r)")
        #expect(try notebooks(r).contains("来自参数"))
    }

    @Test("没有 --vault 时用 FOLIO_VAULT，优先于配置文件")
    func environmentBeatsConfig() throws {
        let s = try CLISandbox()
        let env = try makeVault(s, "EnvVault", notebook: "来自环境变量")
        let config = try makeVault(s, "ConfigVault", notebook: "来自配置")
        s.environment["FOLIO_VAULT"] = env.path
        try writeConfig(s, vault: config.path)

        let r = try s.run("notebook", "list", "--json")

        #expect(try notebooks(r).contains("来自环境变量"), "\(r)")
    }

    @Test("没有参数和环境变量时用配置文件里的 Vault")
    func configFile() throws {
        let s = try CLISandbox()
        let config = try makeVault(s, "ConfigVault", notebook: "来自配置")
        s.environment["FOLIO_VAULT"] = nil
        try writeConfig(s, vault: config.path)

        let r = try s.run("notebook", "list", "--json")

        #expect(try notebooks(r).contains("来自配置"), "\(r)")
    }

    @Test("都没有时采用 iCloud Drive/Folio，前提是它有 Notebooks/")
    func defaultICloudVault() throws {
        let s = try CLISandbox()
        s.environment["FOLIO_VAULT"] = nil
        try FileManager.default.createDirectory(
            at: s.iCloudVault.appending(path: "Notebooks/来自 iCloud"), withIntermediateDirectories: true)

        let r = try s.run("notebook", "list", "--json")

        #expect(try notebooks(r).contains("来自 iCloud"), "\(r)")
    }

    @Test("iCloud Drive/Folio 没有 Notebooks/ 时报 vault_missing（退出码 6），不建任何目录")
    func defaultWithoutNotebooks() throws {
        let s = try CLISandbox()
        s.environment["FOLIO_VAULT"] = nil
        try FileManager.default.createDirectory(at: s.iCloudVault, withIntermediateDirectories: true)

        let r = try s.run("notebook", "list", "--json")

        #expect(r.exitCode == 6, "\(r)")
        #expect(r.stdout.isEmpty)
        #expect(r.errorCode == "vault_missing")
        #expect(s.contents(of: s.iCloudVault).isEmpty)
    }

    @Test("--vault 指向没有 Notebooks/ 的目录：报 vault_missing，错误 JSON 含 code、message、hint，绝不建目录")
    func explicitPathThatIsNotAVault() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("notebook", "list", "--json", "--vault", s.vault.path)

        #expect(r.exitCode == 6, "\(r)")
        #expect(r.stdout.isEmpty)
        let error = try r.errorJSON()["error"]
        #expect(error["code"] == "vault_missing")
        #expect(error["message"].string?.isEmpty == false)
        #expect(error["hint"].string?.contains("folio init") == true)
        #expect(s.contents(of: s.vault).isEmpty)
    }

    @Test("FOLIO_VAULT 指向错误路径时不会回落到配置文件")
    func explicitChoiceDoesNotFallThrough() throws {
        let s = try CLISandbox()
        let config = try makeVault(s, "ConfigVault", notebook: "来自配置")
        try writeConfig(s, vault: config.path)
        s.environment["FOLIO_VAULT"] = s.base.appending(path: "Typo").path

        let r = try s.run("notebook", "list", "--json")

        #expect(r.exitCode == 6, "\(r)")
        #expect(!FileManager.default.fileExists(atPath: s.base.appending(path: "Typo").path))
    }

    @Test("人类可读模式下错误以 error:/hint: 行输出到 stderr")
    func humanReadableError() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("notebook", "list")

        #expect(r.exitCode == 6)
        #expect(r.stdout.isEmpty)
        #expect(r.stderr.hasPrefix("error: "))
        #expect(r.stderr.contains("\nhint: "))
    }

    @Test("--vault 接受相对路径和 ~")
    func relativeAndTildePaths() throws {
        let s = try CLISandbox()
        s.environment["FOLIO_VAULT"] = nil
        try FileManager.default.createDirectory(at: s.home.appending(path: "Notes/Notebooks/家里"), withIntermediateDirectories: true)

        let relative = try s.run("notebook", "list", "--json", "--vault", "Vault")
        let tilde = try s.run("notebook", "list", "--json", "--vault", "~/Notes")

        #expect(relative.exitCode == 0, "\(relative)")
        #expect(try notebooks(tilde).contains("家里"), "\(tilde)")
    }
}
