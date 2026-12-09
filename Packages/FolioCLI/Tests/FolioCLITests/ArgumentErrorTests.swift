import Foundation
import Testing

/// The entry point takes over swift-argument-parser's errors: exit code 2 (not 64) and the same error protocol.
@Suite("参数错误：退出码 2 与错误 JSON")
struct ArgumentErrorTests {
    @Test("未知子命令：退出码 2，--json 时 stderr 是 invalid_arguments 错误 JSON，stdout 为空")
    func unknownSubcommand() throws {
        let s = try CLISandbox()

        let r = try s.run("notebook", "frobnicate", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.stdout.isEmpty)
        let error = try r.errorJSON()["error"]
        #expect(error["code"] == "invalid_arguments")
        #expect(error["message"].string?.isEmpty == false)
        #expect(error.keys.isSuperset(of: ["code", "message", "hint"]))
    }

    @Test("未知选项：退出码 2")
    func unknownOption() throws {
        let s = try CLISandbox()

        let r = try s.run("notebook", "list", "--bogus", "--json")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.errorCode == "invalid_arguments")
    }

    @Test("缺少必需参数：退出码 2；不带 --json 时 stderr 是 error: 行")
    func missingArgument() throws {
        let s = try CLISandbox()

        let r = try s.run("init")

        #expect(r.exitCode == 2, "\(r)")
        #expect(r.stdout.isEmpty)
        #expect(r.stderr.hasPrefix("error: "))
    }

    @Test("--help 正常退出（0），帮助输出到 stdout")
    func help() throws {
        let s = try CLISandbox()

        let r = try s.run("--help")

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("USAGE: folio"))
        #expect(r.stdout.contains("notebook"))
    }

    @Test("不带子命令：显示帮助并退出码 0")
    func noSubcommand() throws {
        let s = try CLISandbox()

        let r = try s.run()

        #expect(r.exitCode == 0, "\(r)")
        #expect(r.stdout.contains("USAGE: folio"))
    }
}
