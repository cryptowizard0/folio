import ArgumentParser
import Foundation

/// `folio`: the root command. One group or command per entry, in the order `folio --help` lists them
/// (spec #16 command surface). Each group lives in `Commands/<Group>/` and lists its own subcommands.
public struct FolioCommand: ParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "folio",
        abstract: "Read and edit a Folio Vault from the command line.",
        discussion: """
            Every command prints human-readable text by default, or exactly one JSON document on stdout with --json \
            (errors then go to stderr as {"error": {"code", "message", "hint"}}).

            Exit codes: 0 ok, 1 internal_error, 2 invalid_arguments, 3 not_found, 4 revision_mismatch, 5 ambiguous, \
            6 vault_missing, 7 not_downloaded, 8 protected, 9 permission_denied / io_error, 10 partial (note mget \
            read only some of its Notes).
            """,
        subcommands: [
            SetupCommand.self,
            InitCommand.self,
            ConfigCommand.self,
            StatusCommand.self,
            SyncCommand.self,
            NotebookCommand.self,
            NoteCommand.self,
            AttachmentCommand.self,
            SearchCommand.self,
            BookCommand.self,
            TrashCommand.self,
        ]
    )

    public init() {}
}

/// The entry point (`folio/main.swift`). Runs the command and turns every failure — ArgumentParser's parse and
/// validation errors included — into the error protocol and its exit code.
public enum CLI {
    public static func main(_ arguments: [String] = Array(CommandLine.arguments.dropFirst())) -> Never {
        // Known before parsing, so even a parse error is reported as JSON.
        let output = Output(json: arguments.prefix { $0 != "--" }.contains("--json"))
        do {
            var command = try FolioCommand.parseAsRoot(joiningDashedValues(arguments))
            try command.run()
            exit(0)
        } catch {
            guard let failure = failure(for: error) else {
                FolioCommand.exit(withError: error) // --help, --version (printed on stdout), or an ExitCode
            }
            output.report(failure)
            exit(failure.code.exitCode)
        }
    }

    /// The failure `main` reports for `error`: the Vault's and the file system's errors by their mapping,
    /// ArgumentParser's parse and validation errors as `invalid_arguments`, anything else as `internal_error`.
    /// `nil` for what isn't a failure to report: `--help`, `--version` or an `ExitCode`.
    static func failure(for error: any Error) -> CLIError? {
        if let failure = CLIError(error) { return failure }
        if error is ExitCode { return nil }
        switch FolioCommand.exitCode(for: error) {
        case .success:
            return nil
        case .validationFailure:
            return CLIError(
                .invalidArguments, FolioCommand.message(for: error), hint: usageHint(FolioCommand.fullMessage(for: error)))
        default:
            return CLIError(.internalError, String(describing: error))
        }
    }

    /// Joins `--option` and a following value that starts with `---` (a Markdown thematic break, say) into
    /// `--option=---…`. ArgumentParser rejects any argument starting with `---` as an invalid option before it
    /// knows the previous one takes a value, even with `parsing: .unconditional`; no folio option starts with `---`,
    /// so such an argument can only be a value. Values starting with `-` or `--` already work.
    static func joiningDashedValues(_ arguments: [String]) -> [String] {
        var joined: [String] = []
        for argument in arguments {
            if argument.hasPrefix("---"), let option = joined.last, option.hasPrefix("--"), option.count > 2,
               !option.contains("="), !joined.contains("--") {
                joined[joined.count - 1] = "\(option)=\(argument)"
            } else {
                joined.append(argument)
            }
        }
        return joined
    }

    /// ArgumentParser's "See 'folio … --help' for more information." line, if any.
    private static func usageHint(_ fullMessage: String) -> String? {
        fullMessage.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("See '") }
    }
}
