/// What a person has open in a form, and what they have begun to type there. It is on the device with the form, so
/// that all of it is there again after a restart.
public struct FormView: Sendable, Equatable, Codable {
    /// A sheet over the form.
    public enum Sheet: Sendable, Hashable, Codable {
        case type, area, tags, seller
        /// The products that were found on the photos.
        case products
        /// The item that a custom field leads to.
        case link(CustomField.ID)
    }

    public var isPurchaseOpen = false
    public var isMoreOpen = false
    public var sheet: Sheet?
    /// The text in the sheet for tags.
    public var tag = ""
    /// What was entered for a new seller. Nil while its page is closed.
    public var seller: [String: String]?

    public init() {}
}
