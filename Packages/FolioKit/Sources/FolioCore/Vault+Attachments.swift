import Foundation

extension Vault {
    /// Stores an image pasted or dropped into the Note `id` as an Attachment in `Attachments/`, named
    /// `yyyyMMdd-HHmmss-xxxx.<ext>` (time from the Vault clock plus 4 random characters), and returns the link
    /// to put in the body: the Attachment's path relative to the Note's folder (`../../Attachments/…` for a
    /// Note directly in a Notebook). Attachments belong to no Notebook and aren't indexed.
    ///
    /// `fileExtension` is the image type (`png`, `jpg`…); it is lower-cased, and anything unusable becomes `png`.
    public func addAttachment(_ data: Data, fileExtension: String, to id: NoteID) throws -> String {
        guard let note = NotePath(id.path), FileManager.default.fileExists(atPath: layout.url(id.path).path) else {
            throw VaultError.noteNotFound(id)
        }
        return try mutation.withLock {
            let ext = Self.attachmentExtension(fileExtension)
            let stamp = Self.attachmentTimestamp(clock.now(), timeZone: clock.timeZone)
            var path: String
            repeat {
                path = "\(VaultLayout.attachments)/\(stamp)-\(Self.randomSuffix()).\(ext)"
            } while FileManager.default.fileExists(atPath: layout.url(path).path)
            try files.write(data, to: layout.url(path))
            return Self.relativePath(to: path, from: note.directory)
        }
    }

    /// `to` relative to the directory `from`; both Vault-relative.
    static func relativePath(to path: String, from directory: String) -> String {
        let target = path.split(separator: "/")
        let base = directory.split(separator: "/")
        let common = zip(target, base).prefix { $0 == $1 }.count
        let ups = Array(repeating: "..", count: base.count - common)
        return (ups + target.dropFirst(common).map(String.init)).joined(separator: "/")
    }

    private static func attachmentExtension(_ raw: String) -> String {
        let ext = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return !ext.isEmpty && ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? ext : "png"
    }

    private static func attachmentTimestamp(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    private static func randomSuffix() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<4).map { _ in alphabet.randomElement()! })
    }
}
