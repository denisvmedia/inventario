/// What a backup does to the records that are already there.
public enum RestoreWay: String, CaseIterable, Sendable {
    case add = "merge_add"
    case update = "merge_update"
    case replace = "full_replace"
}
