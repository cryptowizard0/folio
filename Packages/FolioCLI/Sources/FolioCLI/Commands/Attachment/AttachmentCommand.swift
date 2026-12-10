import ArgumentParser

/// `folio attachment …`
struct AttachmentCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "attachment",
        abstract: "Add images to Notes as Attachments.",
        subcommands: [
            AttachmentAdd.self,
        ]
    )
}
