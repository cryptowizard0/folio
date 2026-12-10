import Foundation
import Testing
@testable import FolioCLI

/// Exit codes 9 (`io_error`) and 1 (`internal_error`). `io_error` has a natural trigger (the CLI index can't be
/// created); `internal_error` is whatever no mapping claims, which no command can be made to throw on purpose, so
/// it is checked at the entry point's error mapping.
@Suite("退出码 9（io_error）与 1（internal_error）")
struct ExitCodeTests {
    @Test("CLI 索引所在的位置被一个文件占着、索引建不起来：io_error（退出码 9），stdout 为空")
    func indexThatCantBeCreatedIsAnIOError() throws {
        let s = try CLISandbox()
        try FileManager.default.createDirectory(at: s.indexDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "not a folder".write(to: s.indexDirectory, atomically: true, encoding: .utf8)

        let r = try s.run("note", "list", "--json")

        #expect(r.exitCode == 9, "\(r)")
        #expect(r.errorCode == "io_error")
        #expect(r.stdout.isEmpty)
    }

    @Test("没有任何映射认领的错误：internal_error（退出码 1）；Vault 和文件系统的错误各有自己的退出码")
    func unmappedErrorsAreInternalErrors() throws {
        struct Unexpected: Error {}

        let unexpected = CLI.failure(for: Unexpected())
        let cocoa = CLI.failure(for: CocoaError(.fileWriteUnknown))
        let posix = CLI.failure(for: POSIXError(.EACCES))

        #expect(unexpected?.code == .internalError)
        #expect(unexpected?.code.exitCode == 1)
        #expect(cocoa?.code == .ioError)
        #expect(cocoa?.code.exitCode == 9)
        #expect(posix?.code == .permissionDenied)
        #expect(posix?.code.exitCode == 9)
    }
}
