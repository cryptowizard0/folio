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

    // MARK: - Skill

    @Test("探测到 Claude Code、Codex、Antigravity 的配置目录时，在各自的 Skill 目录建立指向内置 Skill 的软链")
    func linksTheSkillForEachDetectedAgent() throws {
        let s = try CLISandbox()
        for directory in [".claude", ".codex", ".gemini"] { try s.makeDirectory(directory) }

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let source = CLISandbox.expectedSkillSource
        #expect(FileManager.default.fileExists(atPath: source.appending(path: "SKILL.md").path))
        let links = [".claude/skills/folio", ".agents/skills/folio", ".gemini/config/skills/folio"]
        for link in links {
            #expect(s.symlinkDestination(s.home.appending(path: link)) == source.path, "\(link)")
            #expect(FileManager.default.fileExists(atPath: s.home.appending(path: "\(link)/SKILL.md").path), "\(link)")
        }
        let skills = try r.json()["skills"].array
        #expect(skills.map(\.["agent"]) == ["Claude Code", "Codex", "Antigravity"])
        #expect(skills.map(\.["path"]) == links.map { .string(s.home.appending(path: $0).path) })
        #expect(skills.allSatisfy { $0["status"] == "created" && $0["mode"] == "link" })
        #expect(try r.json()["skillSource"] == .string(source.path))
    }

    @Test("只为本机已有的 Agent 建软链；一个都没有时不建任何 Skill 目录，并提示用 --skill-dir")
    func onlyDetectedAgents() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".gemini")

        let one = try s.run("setup", "--json")

        #expect(try one.json()["skills"].array.map(\.["agent"]) == ["Antigravity"])
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".claude").path))
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".agents").path))

        let t = try CLISandbox()
        let none = try t.run("setup", "--json")

        #expect(none.exitCode == 0, "\(none)")
        #expect(try none.json()["skills"].array.isEmpty)
        #expect(try none.json()["hints"].array.contains { $0.string?.contains("--skill-dir") == true })
        #expect(none.stderr.contains("--skill-dir"), "\(none)")
        #expect(t.contents(of: t.home) == [".local", ".local/bin", ".local/bin/folio"])
    }

    @Test("Claude Code 的配置目录按 CLAUDE_CONFIG_DIR 找，Codex 也按 CODEX_HOME 探测")
    func agentConfigDirectoriesFromEnvironment() throws {
        let s = try CLISandbox()
        let claude = s.base.appending(path: "claude-config", directoryHint: .isDirectory)
        let codex = s.base.appending(path: "codex-home", directoryHint: .isDirectory)
        for directory in [claude, codex] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        s.environment["CLAUDE_CONFIG_DIR"] = claude.path
        s.environment["CODEX_HOME"] = codex.path

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 0, "\(r)")
        let source = CLISandbox.expectedSkillSource.path
        #expect(s.symlinkDestination(claude.appending(path: "skills/folio")) == source)
        #expect(s.symlinkDestination(s.home.appending(path: ".agents/skills/folio")) == source)
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".claude").path))
    }

    @Test("--skill-dir 手动指定 Skill 目录（可多次），这时不再自动探测")
    func explicitSkillDirectories() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".claude")
        let first = s.base.appending(path: "agent-a/skills", directoryHint: .isDirectory)
        let second = s.base.appending(path: "agent-b/skills", directoryHint: .isDirectory)

        let r = try s.run("setup", "--skill-dir", first.path, "--skill-dir", second.path, "--json")

        #expect(r.exitCode == 0, "\(r)")
        let source = CLISandbox.expectedSkillSource.path
        #expect(s.symlinkDestination(first.appending(path: "folio")) == source)
        #expect(s.symlinkDestination(second.appending(path: "folio")) == source)
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".claude/skills").path))
        #expect(try r.json()["skills"].array.map(\.["agent"]) == [.null, .null])
    }

    @Test("重复运行时 Skill 软链保持不变（unchanged），指向别处的旧软链被替换")
    func skillLinksAreIdempotent() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".claude/skills")
        try s.makeDirectory(".codex")
        let stale = s.home.appending(path: ".claude/skills/folio")
        try FileManager.default.createSymbolicLink(atPath: stale.path, withDestinationPath: "/Old/Folio.app/Contents/Resources/Skills/folio")

        let first = try s.run("setup", "--json")
        let second = try s.run("setup", "--json")

        #expect(try first.json()["skills"].array.map(\.["status"]) == ["replaced", "created"])
        #expect(try first.json()["skills"][0]["previous"] == "/Old/Folio.app/Contents/Resources/Skills/folio")
        #expect(try second.json()["skills"].array.map(\.["status"]) == ["unchanged", "unchanged"])
        #expect(s.symlinkDestination(stale) == CLISandbox.expectedSkillSource.path)
    }

    @Test("--copy 复制一份 Skill 而不是建软链；再次 --copy 会更新这份复制，改回软链模式也能替换它")
    func copyMode() throws {
        let s = try CLISandbox()
        try s.makeDirectory(".claude")
        let installed = s.home.appending(path: ".claude/skills/folio")

        let first = try s.run("setup", "--copy", "--json")

        #expect(first.exitCode == 0, "\(first)")
        #expect(s.isRealDirectory(installed))
        let original = try Data(contentsOf: CLISandbox.expectedSkillSource.appending(path: "SKILL.md"))
        #expect(try Data(contentsOf: installed.appending(path: "SKILL.md")) == original)
        #expect(try first.json()["skills"][0]["mode"] == "copy")

        try s.write(installed.appending(path: "SKILL.md"), "outdated")
        let again = try s.run("setup", "--copy", "--json")

        #expect(again.exitCode == 0, "\(again)")
        #expect(try again.json()["skills"][0]["status"] == "replaced")
        #expect(try Data(contentsOf: installed.appending(path: "SKILL.md")) == original)

        let linked = try s.run("setup", "--json")

        #expect(linked.exitCode == 0, "\(linked)")
        #expect(s.symlinkDestination(installed) == CLISandbox.expectedSkillSource.path)
    }

    @Test("Skill 目录里已有别人的 folio 文件夹时不覆盖：报 protected（8），CLI 软链也不建")
    func refusesToOverwriteSomeoneElsesSkill() throws {
        let s = try CLISandbox()
        try s.write(s.home.appending(path: ".claude/skills/folio/SKILL.md"), "mine")

        let r = try s.run("setup", "--json")

        #expect(r.exitCode == 8, "\(r)")
        #expect(try r.errorJSON()["error"]["conflicts"][0] == .string(s.home.appending(path: ".claude/skills/folio").path))
        let skill = try Data(contentsOf: s.home.appending(path: ".claude/skills/folio/SKILL.md"))
        #expect(String(decoding: skill, as: UTF8.self) == "mine")
        #expect(!FileManager.default.fileExists(atPath: s.home.appending(path: ".local").path))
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
