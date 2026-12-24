public enum ItemStatus: String, CaseIterable, Sendable {
    case inUse = "in_use"
    case sold, lost, disposed
    case writtenOff = "written_off"
    case donated, stolen
}
