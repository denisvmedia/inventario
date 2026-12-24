/// Why an entry is in the inbox. The first one shows them all.
public enum InboxReason: String, CaseIterable, Sendable {
    case all = ""
    case draft
    case itemDraft = "item_draft"
    case intake
}
