import Foundation
import Testing

@Suite("folio setup")
struct SetupTests {
    @Test("folio setup 在 ~/.local/bin 建立指向当前 folio 二进制的软链")
    func linksTheCLI() throws {
        let s = try CLISandbox()

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let link = s.home.appending(path: ".local/bin/folio")
        #expect(s.symlinkDestination(link) == CLISandbox.resolvedBinary.path)
        #expect(try r.json()["cli"]["path"] == .string(link.path))
        #expect(try r.json()["cli"]["status"] == "created")
    }

    @Test("再次运行 folio setup 不出错，已正确的软链报告 unchanged")
    func runningTwiceIsIdempotent() throws {
        let s = try CLISandbox()
        try s.run("setup")

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["cli"]["status"] == "unchanged")
        #expect(s.symlinkDestination(s.home.appending(path: ".local/bin/folio")) == CLISandbox.resolvedBinary.path)
    }

    @Test("旧的 folio 软链（如旧版 Folio.app 的位置）被改指向当前二进制，报告 replaced 和原目标")
    func replacesAStaleLink() throws {
        let s = try CLISandbox()
        let link = s.home.appending(path: ".local/bin/folio")
        try s.makeDirectory(".local/bin")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/Old/Folio.app/Contents/MacOS/folio")

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(s.symlinkDestination(link) == CLISandbox.resolvedBinary.path)
        #expect(try r.json()["cli"]["status"] == "replaced")
        #expect(try r.json()["cli"]["previous"] == "/Old/Folio.app/Contents/MacOS/folio")
    }

    @Test("目标位置已有真实文件时不覆盖：报 protected（8），什么都不改")
    func refusesToOverwriteARealFile() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".claude")
        let file = s.home.appending(path: ".local/bin/folio")
        try s.write(file, "#!/bin/sh\necho mine\n")

        let r = try s.run("setup", "--json", "--vault", s.vault.path)

        #expect(r.exitCode == 8, "\(r)")
        #expect(r.errorCode == "protected")
        #expect(try r.errorJSON()["error"]["conflicts"][0] == .string(file.path))
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self) == "#!/bin/sh\necho mine\n")
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".claude/skills").path))
        #expect(!FileManager.default.fileExists(atPath: s.configFile.path))
    }

    @Test("--vault 把默认 Vault 写进 ~/.config/folio/config.json，保留其他字段，之后的命令不带 --vault 也能用")
    func writesTheDefaultVault() throws {
        let s = try CLISandbox()
        s.environment["FOLIO_VAULT"] = nil
        try s.write(s.configFile, #"{"vault": "/old", "other": 1}"#)

        let r = try s.run("setup", "--vault", s.vault.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["vault"]["path"] == .string(s.vault.path))
        let config = try JSON(parsing: String(decoding: try Data(contentsOf: s.configFile), as: UTF8.self))
        #expect(config["vault"] == .string(s.vault.path))
        #expect(config["other"] == .number(1))
        #expect(try s.run("notebook", "list").exitCode == 0)
    }

    @Test("--vault 不是 Vault（没有 Notebooks/）时报 vault_missing（6），软链和配置都不动")
    func rejectsAFolderThatIsNotAVault() throws {
        let s = try CLISandbox(initializeVault: false)

        let r = try s.run("setup", "--vault", s.vault.path, "--json")

        #expect(r.exitCode == 6, "\(r)")
        #expect(r.errorCode == "vault_missing")
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".local").path))
        #expect(!FileManager.default.fileExists(atPath: s.configFile.path))
        #expect(s.contents(of: s.vault).isEmpty)
    }

    @Test("不带 --vault 时不改配置文件")
    func leavesTheConfigAloneWithoutVault() throws {
        let s = try CLISandbox()

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(try r.json()["vault"].isNull)
        #expect(!FileManager.default.fileExists(atPath: s.configFile.path))
    }

    @Test("--bin-dir 指定软链放在哪个目录（不存在就创建）")
    func customBinDirectory() throws {
        let s = try CLISandbox()
        let bin = s.base.appending(path: "My Tools/bin", directoryHint: .isDirectory)

        let r = try s.run("setup", "--bin-dir", bin.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        #expect(s.symlinkDestination(bin.appending(path: "folio")) == CLISandbox.resolvedBinary.path)
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".local/bin/folio").path))
    }

    @Test("bin 目录不在 PATH 里时给出怎么加进 PATH 的提示；在 PATH 里则不提示")
    func pathHint() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".claude") // an Agent, so the only possible hint is about PATH
        let bin = s.home.appending(path: ".local/bin")

        let missing = try s.run("setup", "--json")
        s.environment["PATH"] = "/usr/bin:\(bin.path):/bin"
        let present = try s.run("setup", "--json")
        let human = try s.run("setup", "--bin-dir", s.base.appending(path: "elsewhere").path)

        #expect(try missing.json()["cli"]["inPath"] == false)
        #expect(missing.stderr.contains("PATH"), "\(missing)")
        #expect(try missing.json()["hints"].array.contains { $0.string?.contains("export PATH=") == true })
        #expect(try present.json()["cli"]["inPath"] == true)
        #expect(!present.stderr.contains("PATH"), "\(present)")
        #expect(try present.json()["hints"].array.isEmpty)
        #expect(human.stderr.contains("export PATH="), "\(human)")
        #expect(human.stdout.contains("folio"), "\(human)")
    }
}

extension CLISandbox {
    /// The real file of the binary under test (setup links to it, not to a symlink in front of it).
    static var resolvedBinary: URL { binary.resolvingSymlinksInPath() }

    /// What `setup` should link the Skill to: the Skill inside Folio.app when the binary is Folio.app's,
    /// otherwise the repository's `Skills/folio` (development builds).
    static var expectedSkillSource: URL {
        let binary = resolvedBinary
        let contents = binary.deletingLastPathComponent().deletingLastPathComponent()
        if contents.lastPathComponent == "Contents", contents.deletingLastPathComponent().pathExtension == "app" {
            return contents.appending(path: "Resources/Skills/folio", directoryHint: .isDirectory)
        }
        // <repo>/Packages/FolioCLI/Tests/FolioCLITests/SetupTests.swift
        var repo = URL(filePath: #filePath)
        for _ in 0..<5 { repo.deleteLastPathComponent() }
        return repo.appending(path: "Skills/folio", directoryHint: .isDirectory).resolvingSymlinksInPath()
    }

    /// The destination stored in the symlink at `url`, or `nil` if it isn't a symlink.
    func symlinkDestination(_ url: URL) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
    }

    /// Whether `url` is a real directory (not a symlink to one).
    func isRealDirectory(_ url: URL) -> Bool {
        guard let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        else { return false }
        return type == .typeDirectory
    }

    func makeDirectory(_ path: String) throws {
        try FileManager.default.createDirectory(at: home.appending(path: path), withIntermediateDirectories: true)
    }
}
