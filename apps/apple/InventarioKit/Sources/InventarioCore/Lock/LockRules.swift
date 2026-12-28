/// The rules of the app lock that both mobile apps follow.
public enum LockRules {
    /// How many digits a PIN has.
    public static let length = 4...8
    /// After how many minutes away the app asks for the PIN again.
    public static let delays = [0, 1, 5, 15]
    static let usualDelay = 1
    /// How many wrong PINs in a row begin the first wait.
    private static let missesBeforeWait = 5

    /// Whether the PIN is one of the first that a child tries, such as 1111, 1234 or 4321.
    public static func isEasy(_ pin: String) -> Bool {
        let digits = pin.compactMap(\.wholeNumberValue)
        let steps = Set(zip(digits.dropFirst(), digits).map { $0 - $1 })
        return steps.count == 1 && steps.isSubset(of: [-1, 0, 1])
    }

    /// Half a minute after the fifth wrong PIN, then twice as long after each one, up to a quarter of an hour.
    static func wait(after misses: Int) -> Duration {
        guard misses >= missesBeforeWait else { return .zero }
        // The sixth step is longer than the limit, so the shift stays small.
        return .seconds(min(30 << min(misses - missesBeforeWait, 5), 900))
    }

    static func locks(after away: Duration, minutes: Int) -> Bool { away >= .seconds(minutes * 60) }
}
