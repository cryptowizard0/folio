import Foundation

/// Where the API key of each provider entry is kept, keyed by the entry's `id` (docs/ai.md §3.6). Behind a protocol so
/// the file can become a Keychain item once the app is signed with a team (no other code changes).
public protocol APIKeyStore: Sendable {
    /// `nil` when no key is stored for this provider.
    func key(for providerID: UUID) throws -> String?
    /// Leading and trailing whitespace is dropped; an empty key removes the stored one.
    func setKey(_ key: String, for providerID: UUID) throws
    /// Does nothing when no key is stored.
    func removeKey(for providerID: UUID) throws
}

/// Keeps each key in its own file in a local folder: the folder `0700`, the files `0600`, both excluded from backups.
/// Not the Keychain: an ad-hoc signed app would ask for the login password after every rebuild (docs/ai.md §3.6).
/// The folder must be local to this Mac and outside the Vault, which is synced.
public struct FileAPIKeyStore: APIKeyStore {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `Application Support/Folio/AI Keys`: in the app's sandbox container, never synced.
    public static func defaultDirectory() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appending(path: "Folio/AI Keys", directoryHint: .isDirectory)
    }

    public func key(for providerID: UUID) throws -> String? {
        do {
            let key = String(decoding: try Data(contentsOf: file(for: providerID)), as: UTF8.self)
            return key.isEmpty ? nil : key
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func setKey(_ key: String, for providerID: UUID) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return try removeKey(for: providerID) }
        try prepareDirectory()
        // Written to a temporary file created 0600 (never readable by others, not even briefly), then moved over.
        let temporary = directory.appending(path: ".\(providerID.uuidString).\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: Data(key.utf8))
            try handle.close()
            guard rename(temporary.path, file(for: providerID).path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        var file = file(for: providerID)
        try excludeFromBackup(&file)
    }

    public func removeKey(for providerID: UUID) throws {
        do {
            try FileManager.default.removeItem(at: file(for: providerID))
        } catch CocoaError.fileNoSuchFile {
            // Already gone.
        }
    }

    private func file(for providerID: UUID) -> URL {
        directory.appending(path: "\(providerID.uuidString).key", directoryHint: .notDirectory)
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        var directory = directory
        try excludeFromBackup(&directory)
    }

    private func excludeFromBackup(_ url: inout URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
