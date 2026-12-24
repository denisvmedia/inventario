/// The paper that labels are printed on.
public enum LabelSheet: String, CaseIterable, Sendable {
    case single, a4Paper = "a4", letter

    public var columns: Int { self == .single ? 1 : 3 }

    public var rows: Int {
        switch self {
        case .single: 1
        case .a4Paper: 7
        case .letter: 10
        }
    }
}
