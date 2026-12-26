import InventarioCore
import SwiftUI

extension UIKeyboardType {
    /// For a number in a form. On an iPad a pad with digits floats above the form and can cover its field.
    static var digits: UIKeyboardType { on(phone: .numberPad) }
    static var amount: UIKeyboardType { on(phone: .decimalPad) }

    private static func on(phone type: UIKeyboardType) -> UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : type
    }
}

/// A day in a form.
struct DayRow: View {
    let name: LocalizedStringResource
    @Binding var day: Day

    var body: some View {
        DatePicker(selection: moment, in: Self.range, displayedComponents: .date) { Text(name) }
            // A day is the same everywhere.
            .environment(\.timeZone, .gmt)
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("care-day-\(name.key)")
    }

    private var moment: Binding<Date> {
        Binding { day.start } set: { day = Day(utc: $0) }
    }

    /// The years that the server takes for a reminder.
    private static let range = (Day("1900-01-01")?.start ?? .distantPast)...(Day("2200-12-31")?.start ?? .distantFuture)
}

/// A day that can be missing. A switch takes it away.
struct OptionalDayRows: View {
    let name: LocalizedStringResource
    @Binding var day: Day?
    /// The day that the choice begins with.
    let usual: Day

    var body: some View {
        Toggle(isOn: Binding { day != nil } set: { day = $0 ? usual : nil }) { Text(name) }
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("care-has-\(name.key)")
        if let day { DayRow(name: .Item.statusDate, day: Binding { day } set: { self.day = $0 }) }
    }
}

/// What a repair has cost. The currency matters only with an amount.
struct CostRows: View {
    @Binding var fields: CareFields
    let focus: FocusState<CareField?>.Binding
    let isAsked: Bool

    var body: some View {
        FieldRow(.Care.cost, text: $fields.cost, focus: focus, .cost)
            .keyboardType(.amount)
            .accessibilityIdentifier("care-cost")
        if let error, fields.problem == .cost { ErrorRow(error) }
        if fields.hasCost {
            FieldRow(.Shell.currency, text: $fields.currency, focus: focus, .currency)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityIdentifier("care-currency")
            if let error, fields.problem == .currency { ErrorRow(error) }
        }
    }

    private var error: LocalizedStringResource? {
        Self.error(of: fields, isAsked: isAsked, focus: focus.wrappedValue)
    }

    /// What is wrong with the cost. While the person is still typing it, it is no mistake.
    static func error(of fields: CareFields, isAsked: Bool, focus: CareField?) -> LocalizedStringResource? {
        switch fields.problem {
        case .cost: isAsked || focus != .cost ? .Item.amountError : nil
        case .currency: isAsked || focus != .currency ? .Care.currencyError : nil
        case nil: nil
        }
    }
}

/// The fields of a reminder: what it is about, its day, how it repeats, and when it tells about itself.
struct ReminderRows: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var fields: CareFields
    let focus: FocusState<CareField?>.Binding

    var body: some View {
        Section {
            FieldRow(.Care.reminderTitle, text: $fields.name, focus: focus, .name)
                .textInputAutocapitalization(.sentences)
                .accessibilityIdentifier("care-name")
        }
        Section {
            if let due = fields.due {
                DayRow(name: .Item.statusDate, day: Binding { due } set: { fields.due = $0 })
            }
            if typeSize.isAccessibilitySize {
                // The menu has one line for the choice, which is too short for a large word.
                units.pickerStyle(.inline)
            } else {
                units
            }
            if fields.repeats != .none {
                FieldRow(.Care.repeatEvery, text: $fields.interval, focus: focus, .interval)
                    .keyboardType(.digits)
                    .accessibilityIdentifier("care-interval")
            }
        }
        Section {
            ForEach(fields.offeredNotices, id: \.self) { days in notice(days) }
        } header: {
            Text(.Care.remindBefore)
        }
    }

    private var units: some View {
        Picker(selection: $fields.repeats) {
            ForEach(RepeatUnit.allCases, id: \.self) { Text($0.label) }
        } label: {
            Text(.Care.repeat)
        }
        .listRowBackground(Color.brandSurface)
        .accessibilityIdentifier("care-repeat")
    }

    private func notice(_ days: Int) -> some View {
        let isOn = fields.notices.contains(days)
        return Button {
            fields.change(notice: days)
        } label: {
            HStack {
                Text(days == 0 ? .Care.sameDay : .Care.days(days))
                    .foregroundStyle(isOn || fields.canChange(notice: days) ? Color.primary : .brandMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(isOn ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!fields.canChange(notice: days))
        .listRowBackground(Color.brandSurface)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("care-notice-\(days)")
    }
}

extension RepeatUnit {
    var label: LocalizedStringResource {
        switch self {
        case .none: .Care.repeatNever
        case .day: .Care.repeatDays
        case .week: .Care.repeatWeeks
        case .month: .Care.repeatMonths
        case .year: .Care.repeatYears
        }
    }
}
