import Foundation

/// A photo or a document that a person has added to a form. It goes to the server after the item.
public struct FormFile: Sendable, Equatable, Codable, Identifiable {
    /// Also the name of its copy in the folder of the form.
    public let id: UUID
    public let title: String
    public let mimeType: String
    /// Whether it belongs to the documents. A photo of a receipt does.
    public let isDocument: Bool
    /// The file, when it was on the server before. It has no copy here.
    public let attachment: Attachment?
    /// The id that the server has given to it.
    var sent: Attachment.ID?
    /// When it started to leave the device for the first time. From then on the server can have it.
    var tried: Date?

    public init(id: UUID, _ staged: StagedFile) {
        self.id = id
        title = staged.title
        mimeType = staged.mimeType
        isDocument = staged.isDocument
        attachment = nil
    }

    public init(_ attachment: Attachment) {
        id = UUID()
        title = attachment.title
        mimeType = attachment.mimeType
        isDocument = !attachment.isPicture
        self.attachment = attachment
        sent = attachment.id
    }

    public var isPhoto: Bool { mimeType.hasPrefix("image/") }
}
