import Foundation

/// One thing `folio setup` puts in place: a symlink at `path` to `source`, or (`--copy`) a copy of the `source`
/// directory. Setup only ever replaces what it can tell is its own — any symlink, or a directory carrying
/// `copyMarker` — and never a real file or directory someone else put there.
struct Placement {
    enum Mode: String, Encodable {
        case link
        case copy
    }

    /// What is at `path` now.
    enum State: Equatable {
        case missing
        /// Already the symlink setup would make.
        case current
        /// A symlink to somewhere else (an older Folio.app, a moved repository): replaced.
        case otherLink(String)
        /// A copy an earlier `setup --copy` made: replaced.
        case ownCopy
        /// Anything else: left alone, and setup refuses to run.
        case foreign
    }

    enum Status: String, Encodable {
        case created
        case unchanged
        case replaced
    }

    /// The file in a copied Skill directory that marks it as setup's (so a later setup may replace it).
    static let copyMarker = ".folio-setup-copy"

    let path: URL
    let source: URL
    let mode: Mode

    var state: State {
        let fileManager = FileManager.default
        if let destination = try? fileManager.destinationOfSymbolicLink(atPath: path.path) {
            return mode == .link && destination == source.path ? .current : .otherLink(destination)
        }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path.path, isDirectory: &isDirectory) else { return .missing }
        if isDirectory.boolValue, fileManager.fileExists(atPath: path.appending(path: Self.copyMarker).path) {
            return .ownCopy
        }
        return .foreign
    }

    /// Puts it in place (creating parent folders) and says what changed. Call only if `state != .foreign`.
    /// A link replaces the old entry atomically (rename over it); a copy is made next to it first.
    func apply() throws -> (status: Status, previous: String?) {
        let state = self.state
        if state == .current { return (.unchanged, nil) }
        let fileManager = FileManager.default
        let parent = path.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let temporary = parent.appending(path: ".\(path.lastPathComponent).folio-setup-\(UUID().uuidString)")
        switch mode {
        case .link:
            try fileManager.createSymbolicLink(atPath: temporary.path, withDestinationPath: source.path)
        case .copy:
            try fileManager.copyItem(at: source, to: temporary)
            try Data(source.path.utf8).write(to: temporary.appending(path: Self.copyMarker))
        }
        do {
            if state == .ownCopy || (mode == .copy && state != .missing) { try fileManager.removeItem(at: path) }
            guard rename(temporary.path, path.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
        switch state {
        case .missing: return (.created, nil)
        case .otherLink(let previous): return (.replaced, previous)
        default: return (.replaced, nil)
        }
    }
}
