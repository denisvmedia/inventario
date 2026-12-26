import InventarioCore

/// A photo in the strip of an item.
struct ItemPhoto: Identifiable, Equatable {
    let id: Attachment.ID
    /// Nil for a photo that the server has made no small pictures of.
    let cover: ItemCover?
    /// Nil until the files of the item are there.
    let file: Attachment?

    /// The cover first, and then the others. The cover comes with the item, so it is there before the files. A file
    /// that has become a document is no photo, even if the item still names it as its cover.
    static func all(_ cover: ItemCover?, in files: [Attachment]?) -> [ItemPhoto] {
        let photos = (files ?? []).filter(\.isPicture).map { file in
            ItemPhoto(id: file.id, cover: file.preview ?? (file.id == cover?.fileID ? cover : nil), file: file)
        }
        guard let cover else { return photos }
        if let first = photos.first(where: { $0.id == cover.fileID }) {
            return [first] + photos.filter { $0.id != first.id }
        }
        let isDocument = files?.contains { $0.id == cover.fileID } == true
        return (isDocument ? [] : [ItemPhoto(id: cover.fileID, cover: cover, file: nil)]) + photos
    }
}
