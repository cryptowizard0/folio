import Foundation
import FolioCore
import FolioReader

/// The error protocol (spec #16): every failure is one of these codes, each with a fixed exit code.
/// In `--json` mode the error goes to stderr as `{"error": {"code", "message", "hint", …details}}`;
/// otherwise as `error: <message>` / `hint: <hint>` lines.
public enum ErrorCode: String, Sendable, CaseIterable {
    case internalError = "internal_error"
    case invalidArguments = "invalid_arguments"
    case notFound = "not_found"
    case revisionMismatch = "revision_mismatch"
    case ambiguous
    case vaultMissing = "vault_missing"
    case notDownloaded = "not_downloaded"
    case protected
    case permissionDenied = "permission_denied"
    case ioError = "io_error"
    /// Only an exit code: `note mget` read some of its Notes but not all (each failure is in its `errors`).
    /// Never the code of an error object.
    case partial

    public var exitCode: Int32 {
        switch self {
        case .internalError: 1
        case .invalidArguments: 2
        case .notFound: 3
        case .revisionMismatch: 4
        case .ambiguous: 5
        case .vaultMissing: 6
        case .notDownloaded: 7
        case .protected: 8
        case .permissionDenied, .ioError: 9
        case .partial: 10
        }
    }
}

/// A failure as the CLI reports it. Commands throw these (or let domain errors through: `CLIError(_:)` maps
/// `VaultError`, `BookError` and file-system errors). `details` are extra keys of the JSON error object,
/// e.g. `candidates` for `ambiguous`.
public struct CLIError: Error, Sendable {
    public var code: ErrorCode
    public var message: String
    public var hint: String?
    public var details: [String: JSONValue]

    public init(_ code: ErrorCode, _ message: String, hint: String? = nil, details: [String: JSONValue] = [:]) {
        self.code = code
        self.message = message
        self.hint = hint
        self.details = details
    }

    public static func invalidArguments(_ message: String, hint: String? = nil) -> CLIError {
        CLIError(.invalidArguments, message, hint: hint)
    }

    public static func notFound(_ message: String, hint: String? = nil) -> CLIError {
        CLIError(.notFound, message, hint: hint)
    }
}

extension CLIError {
    /// The fields of the JSON error object: `{code, message, hint, …details}` (`hint` is `null` when there is none).
    var jsonFields: [String: JSONValue] {
        var fields = details
        fields["code"] = .string(code.rawValue)
        fields["message"] = .string(message)
        fields["hint"] = hint.map(JSONValue.string) ?? .null
        return fields
    }

    /// Maps any error a command let through. `nil` for errors that aren't the Vault's or the file system's
    /// (ArgumentParser's own errors are classified by the entry point).
    init?(_ error: any Error) {
        switch error {
        case let error as CLIError: self = error
        case let error as VaultError: self = Self.mapping(error)
        case let error as BookError: self = Self.mapping(error)
        case let error as CocoaError where error.isFileError:
            let permission: Set<CocoaError.Code> = [.fileReadNoPermission, .fileWriteNoPermission]
            self = CLIError(permission.contains(error.code) ? .permissionDenied : .ioError, Self.describe(error))
        case let error as POSIXError:
            self = CLIError([.EACCES, .EPERM].contains(error.code) ? .permissionDenied : .ioError, error.localizedDescription)
        default:
            let nsError = error as NSError
            if nsError.domain.hasPrefix("GRDB") {
                // The index is busy (another folio still holds its lock after the timeout) or unreadable.
                self = CLIError(.ioError, "The CLI index couldn't be used: \(error)",
                                hint: "Another folio process may be holding it; try again.")
            } else if nsError.domain == NSPOSIXErrorDomain, [Int(EACCES), Int(EPERM)].contains(nsError.code) {
                self = CLIError(.permissionDenied, nsError.localizedDescription)
            } else {
                return nil
            }
        }
    }

    private static func describe(_ error: CocoaError) -> String {
        if let path = error.filePath ?? error.url?.path { return "\(error.localizedDescription) (\(path))" }
        return error.localizedDescription
    }

    static let listHint = "Find Notes with 'folio note list' or 'folio search <query>'."

    static func mapping(_ error: VaultError) -> CLIError {
        switch error {
        case .noteNotFound(let id):
            CLIError(.notFound, "No Note at '\(id.path)'.", hint: listHint)
        case .notebookNotFound(let name):
            CLIError(.notFound, "No Notebook named '\(name)'.", hint: "List Notebooks with 'folio notebook list'.")
        case .inboxIsProtected:
            CLIError(.protected, "Inbox (\(Notebook.inboxName)) can't be renamed or deleted.")
        case .trashItemNotFound(let id):
            CLIError(.notFound, "No Trash item '\(id)'.", hint: "List the Trash with 'folio trash list'.")
        case .vaultMissing:
            CLIError(.vaultMissing, "The Vault is missing: it has no Notebooks/ folder.",
                     hint: "Check the path, or create a Vault there with 'folio init <path>'.")
        case .noteNotDownloaded(let id):
            CLIError(.notDownloaded, "iCloud hasn't downloaded '\(id.path)' to this Mac yet; a download was requested.",
                     hint: "Try again in a moment.", details: ["id": .string(id.path)])
        case .revisionMismatch(let id, let expected, let actual):
            CLIError(.revisionMismatch, "'\(id.path)' changed since revision \(expected); nothing was written.",
                     hint: "Read the Note again ('folio note get'), redo the edit and pass the new revision.",
                     details: ["id": .string(id.path), "expected": .string(expected), "actual": .string(actual)])
        case .bodyHasFrontMatter:
            CLIError(.invalidArguments, "The body starts with a YAML front matter block; Folio never writes front matter.",
                     hint: "Remove the leading '---' block (front matter on disk is kept as it is).")
        case .replaceTextNotFound:
            CLIError(.notFound, "The text to replace doesn't occur in the Note.")
        case .replaceTextNotUnique(let occurrences):
            CLIError(.ambiguous, "The text to replace occurs \(occurrences) times.",
                     hint: "Make it unique, or replace every occurrence with --replace-all.",
                     details: ["occurrences": .int(occurrences)])
        case .titleNotFound(let title, let notebook):
            CLIError(.notFound, notebook.map { "No Note titled '\(title)' in Notebook '\($0)'." } ?? "No Note titled '\(title)'.",
                     hint: listHint)
        case .ambiguousTitle(let title, let candidates):
            CLIError(.ambiguous, "\(candidates.count) Notes are titled '\(title)'.",
                     hint: "Pick one by its id: folio note get <id>.",
                     details: ["candidates": .array(candidates.map { NotePayload.Reference($0).json })])
        }
    }

    static func mapping(_ error: BookError) -> CLIError {
        switch error {
        case .unsupportedFormat(let ext):
            CLIError(.invalidArguments, "Only .epub and .pdf files can be Books, not '.\(ext)'.")
        case .bookNotFound(let id):
            CLIError(.notFound, "No Book with id '\(id.rawValue)'.", hint: "List Books with 'folio book list'.")
        }
    }
}

/// A JSON value for error details (and any other free-form output).
public enum JSONValue: Encodable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
