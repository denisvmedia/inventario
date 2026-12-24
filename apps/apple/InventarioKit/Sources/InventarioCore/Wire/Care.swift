/// What happens to an item over time. The raw value is the path of the records on the server.
public enum CareKind: String, CaseIterable, Sendable {
    case loans, services, reminders, maintenance, supplies
}

/// The unit in which a reminder repeats.
public enum RepeatUnit: String, CaseIterable, Sendable {
    case none, day, week, month, year
}

public enum ReminderNotice {
    /// How many days before its date a reminder can tell about itself.
    public static let days = [0, 1, 3, 7, 14, 30]
}
