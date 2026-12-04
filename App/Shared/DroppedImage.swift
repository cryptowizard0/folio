import Foundation

/// An image pasted or dropped into the editor, about to become an Attachment.
struct DroppedImage: Sendable {
    let data: Data
    /// `png`, `jpg`…
    let fileExtension: String
}
