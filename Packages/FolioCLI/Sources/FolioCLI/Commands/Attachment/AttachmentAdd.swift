import ArgumentParser
import FolioCore
import Foundation
import UniformTypeIdentifiers

/// `folio attachment add <local-file> --note <id>`: copies a local image into the Vault's `Attachments/` (the
/// Note itself isn't changed) and prints the link to put in the Note's body. A point command: no sync unless the
/// Note is addressed by Title alone.
struct AttachmentAdd: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "add",
        abstract: "Store a local image as an Attachment and print its Markdown link for a Note.",
        discussion: """
            The image is copied into Attachments/ under a new name; the Note is not modified. The link is relative \
            to the Note's folder, so insert it into that Note (e.g. with 'folio note edit --append'). Attachments \
            belong to no Notebook and stay when the Note is deleted.
            """)

    @OptionGroup var global: GlobalOptions

    @Argument(help: ArgumentHelp("The image file to add (png, jpg, gif, heic, …).", valueName: "local-file"))
    var file: String

    @Option(help: ArgumentHelp("The NoteID of the Note the image is for.", valueName: "id"))
    var note: String?

    @OptionGroup var lookup: NoteTitleLookupOptions

    func validate() throws {
        if note == nil && lookup.title == nil {
            throw ValidationError("Name the Note: --note <id>, or --title (with --notebook to look in one Notebook).")
        }
        if note != nil && (lookup.title != nil || lookup.notebook != nil) {
            throw ValidationError("Give either --note <id> or --title / --notebook, not both.")
        }
        try lookup.address(id: note).validate()
    }

    func run() throws {
        let url = URL(filePath: (file as NSString).expandingTildeInPath,
                      relativeTo: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory))
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw CLIError.notFound("No file at '\(url.path)'.")
        }
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else {
            throw CLIError.invalidArguments(
                "'\(url.lastPathComponent)' isn't an image; only images can be Attachments.",
                hint: "Give a .png, .jpg, .gif, .heic or other image file.")
        }

        let session = try global.openVault()
        let id = try lookup.address(id: note).locate(in: session)
        let data = try Data(contentsOf: url)
        let link = try session.vault.addAttachment(data, fileExtension: url.pathExtension, to: id)
        let result = Result(path: Self.vaultPath(ofLink: link, from: id), link: link, markdown: "![](\(link))", note: id.path)
        try global.output.emit(result) { result.markdown }
    }

    /// The Attachment's Vault-relative path (`Attachments/…`), from the link relative to the Note's folder.
    private static func vaultPath(ofLink link: String, from id: NoteID) -> String {
        var components = id.path.split(separator: "/").dropLast().map(String.init)
        for part in link.split(separator: "/") {
            if part == ".." { components = components.dropLast() } else { components.append(String(part)) }
        }
        return components.joined(separator: "/")
    }

    /// `{path, link, markdown, note}`: `path` is Vault-relative, `link` is relative to the Note's folder,
    /// `markdown` is the image syntax to insert, `note` is the NoteID.
    struct Result: Encodable {
        let path: String
        let link: String
        let markdown: String
        let note: String
    }
}
