import InventarioCore
import SwiftUI

/// What the rows of a form have in common.
///
/// Each row is a view of a type of its own. SwiftUI looks through the types of all views that are nested in each other,
/// and with the rows written out in the page, that kept a processor busy for minutes.
struct FormRows {
    let model: FormModel
    let focus: FocusState<FormField?>.Binding
    let openDay: Binding<FormField?>
    /// Whether the text is so large that two fields do not fit next to each other.
    let isLarge: Bool
    /// Made once for all rows, because each row needs a part of them.
    let customFields: [CustomField]
    private let order: [FormField]

    init(
        model: FormModel, focus: FocusState<FormField?>.Binding, openDay: Binding<FormField?>, isLarge: Bool
    ) {
        self.model = model
        self.focus = focus
        self.openDay = openDay
        self.isLarge = isLarge
        customFields = model.form?.fields(in: model.context) ?? []
        order = model.fieldOrder
    }

    var values: FormValues { model.form?.values ?? FormValues() }

    func next(after field: FormField) -> FormField? { order.element(after: field) }

    func binding<Value>(_ path: WritableKeyPath<FormValues, Value>) -> Binding<Value> {
        Binding { values[keyPath: path] } set: { new in model.change { $0[keyPath: path] = new } }
    }

    /// The id of the row that a field is in.
    func row(of field: FormField) -> FormField {
        guard !isLarge else { return field }
        return switch field {
        case .type: .quantity
        case .model: .brand
        case .currency: .price
        case .customCurrency(let id): .custom(id)
        default: field
        }
    }
}

/// What a line of a form is for.
enum LineKind {
    case text, name, code, link, amount, number, count, currency

    fileprivate var keyboard: UIKeyboardType {
        switch self {
        case .amount: .amount
        case .number: .signedNumber
        case .count: .count
        case .link: .URL
        case .text, .name, .code, .currency: .default
        }
    }

    fileprivate var capitals: TextInputAutocapitalization {
        switch self {
        case .name: .words
        case .code, .currency: .characters
        case .link: .never
        case .text, .amount, .number, .count: .sentences
        }
    }

    fileprivate var isWords: Bool { self == .text || self == .name }
}

/// One line. Return and Tab go to the next field, also to one that is not on the screen. Each key gets to the model at
/// once.
struct FormLineRow: View {
    let rows: FormRows
    let field: FormField
    let name: LocalizedStringResource
    let kind: LineKind
    let prompt: String
    /// What the number counts.
    let unit: String?
    let text: Binding<String>
    @Environment(\.isEnabled) private var isEnabled

    init(
        _ field: FormField, _ name: LocalizedStringResource, _ text: Binding<String>, kind: LineKind = .text,
        prompt: String = "", unit: String? = nil, in rows: FormRows
    ) {
        self.field = field
        self.name = name
        self.text = text
        self.kind = kind
        self.prompt = prompt
        self.unit = unit
        self.rows = rows
    }

    var body: some View {
        CheckedRow(field: field, rows: rows) {
            HStack(alignment: .lastTextBaseline) {
                FieldRow(name, text: text, prompt: example, focus: rows.focus, field, next: rows.next(after: field))
                    .onSubmit { rows.model.goOn(after: field) }
                    .keyboardType(kind.keyboard)
                    .textInputAutocapitalization(kind.capitals)
                    .autocorrectionDisabled(!kind.isWords)
                    .foregroundStyle(isEnabled ? Color.primary : .brandMuted)
                    .accessibilityIdentifier(field.identifier)
                if let unit { Text(verbatim: unit).foregroundStyle(.brandMuted).padding(.bottom, 4) }
            }
        }
    }

    /// The suggestion waits here while the field has the keyboard, so that it does not get between two keys.
    private var example: String {
        let model = rows.model
        let suggestion = model.form?.pendingSuggestion(for: field, in: model.context) ?? ""
        return suggestion.isEmpty ? prompt : suggestion
    }
}

/// Several lines, in which Return begins a new one.
struct FormTextRow: View {
    let rows: FormRows
    let field: FormField
    let name: LocalizedStringResource
    let kind: LineKind
    let hint: LocalizedStringResource?
    let text: Binding<String>
    @Environment(\.isEnabled) private var isEnabled

    init(
        _ field: FormField, _ name: LocalizedStringResource, _ text: Binding<String>, kind: LineKind = .text,
        hint: LocalizedStringResource? = nil, in rows: FormRows
    ) {
        self.field = field
        self.name = name
        self.text = text
        self.kind = kind
        self.hint = hint
        self.rows = rows
    }

    var body: some View {
        CheckedRow(field: field, rows: rows) {
            LongFieldRow(
                name, text: text, hint: hint, lines: hint == nil ? 2 : 1, focus: rows.focus, field,
                next: rows.next(after: field)
            )
            .keyboardType(kind.keyboard)
            .textInputAutocapitalization(kind == .text ? .sentences : .never)
            .autocorrectionDisabled(!kind.isWords)
            .foregroundStyle(isEnabled ? Color.primary : .brandMuted)
            .accessibilityIdentifier(field.identifier)
        }
    }
}

/// A field with what is wrong with it. Both are one row, so that the form never shows one of them without the other. A
/// text that is only begun is no mistake while the person is in the field.
struct CheckedRow<Content: View>: View {
    let field: FormField
    let rows: FormRows
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content.environment(\.isSuggested, rows.model.isSuggested(field))
            if let text { ErrorText(text).padding(.bottom, 4) }
        }
        .listRowBackground(Color.brandSurface)
        .id(field)
    }

    private var text: LocalizedStringResource? {
        let model = rows.model
        if field == .quantity, model.refusal == .oneUnit { return .Form.oneUnitOnly }
        guard let problem = model.problem(of: field) else { return nil }
        if field != model.asked {
            // An empty form is no mistake.
            if field == .name || field == .type { return nil }
            let isBegun = model.form?.canBecomeValid(field, in: model.context) == true
            if isBegun, rows.focus.wrappedValue == field { return nil }
        }
        return problem.text(currency: model.context.currency)
    }
}

extension FormModel {
    /// Why the last try has failed. A file has no values that a person could check.
    var submissionText: LocalizedStringResource? {
        if case .file(let failure) = refusal { return failure.uploadText }
        return submission.failure?.text
    }

    /// The text at the top of the form, which stays in sight when it is new. The one of a field is with the field.
    var error: LocalizedStringResource? {
        if case .changed = refusal { .Form.changedElsewhere } else { submissionText }
    }
}

/// Two fields next to each other. In large text they are rows of their own.
struct SideBySide<First: View, Second: View>: View {
    let isStacked: Bool
    let id: FormField
    /// The part of the width that the second one gets.
    let second: CGFloat
    @ViewBuilder let first: First
    @ViewBuilder let last: Second

    init(
        isStacked: Bool, id: FormField, second: CGFloat = 0.5, @ViewBuilder first: () -> First,
        @ViewBuilder second last: () -> Second
    ) {
        self.isStacked = isStacked
        self.id = id
        self.second = second
        self.first = first()
        self.last = last()
    }

    var body: some View {
        if isStacked {
            first
            last
        } else {
            Columns(second: second) {
                first
                last.overlay(alignment: .leading) {
                    Rectangle().fill(.separator).frame(width: 1).padding(.vertical, 6).offset(x: -Columns.gap / 2)
                }
            }
            .listRowBackground(Color.brandSurface)
            .id(id)
        }
    }

    private struct Columns: Layout {
        static var gap: CGFloat { 24 }
        let second: CGFloat

        private func widths(in width: CGFloat) -> [CGFloat] {
            let room = max(0, width - Self.gap)
            return [room * (1 - second), room * second]
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions().width
            let heights = zip(subviews, widths(in: width)).map { view, width in
                view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            }
            return CGSize(width: width, height: heights.max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var start = bounds.minX
            for (view, width) in zip(subviews, widths(in: bounds.width)) {
                view.place(
                    at: CGPoint(x: start, y: bounds.minY),
                    proposal: ProposedViewSize(width: width, height: bounds.height)
                )
                start += width + Self.gap
            }
        }
    }
}

/// Looks like the text fields around it, and opens a choice.
struct PickRow: View {
    @Environment(\.isSuggested) private var isSuggested
    let name: String
    let value: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PickLabel(name: name, value: value, symbol: symbol)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.brandSurface)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: value))
        .accessibilityHint(isSuggested ? Text(.Camera.suggested) : Text(verbatim: ""))
    }
}

struct PickLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isSuggested) private var isSuggested
    let name: String
    let value: String
    var symbol: String?
    var arrow = "chevron.up.chevron.down"

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(verbatim: name).font(.fieldName).foregroundStyle(.brandMuted)
                    if isSuggested { SuggestionMark() }
                }
                HStack(spacing: 8) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(.tint).imageScale(.small) }
                    // An empty line has the height of one with a text.
                    Text(verbatim: value.isEmpty ? " " : value)
                        .foregroundStyle(isEnabled ? Color.primary : .brandMuted)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: arrow)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.brandMuted)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

/// A day that can be missing. A tap opens a calendar below it.
struct DayRow: View {
    let rows: FormRows
    let field: FormField
    let name: String
    @Binding var text: String
    /// Whether the calendar starts with today as the choice. Otherwise there is no day until the person chooses one.
    let startsToday: Bool

    init(_ field: FormField, _ name: String, _ text: Binding<String>, startsToday: Bool, in rows: FormRows) {
        self.field = field
        self.name = name
        _text = text
        self.startsToday = startsToday
        self.rows = rows
    }

    private var identifier: String { field.identifier }

    private var isOpen: Bool {
        get { rows.openDay.wrappedValue == field }
        nonmutating set {
            // The keyboard would cover the calendar.
            if newValue { rows.focus.wrappedValue = nil }
            rows.openDay.wrappedValue = newValue ? field : nil
        }
    }

    var body: some View {
        CheckedRow(field: field, rows: rows) { row }
        if isOpen {
            DatePicker(selection: day, displayedComponents: .date) { Text(verbatim: name) }
                .datePickerStyle(.graphical)
                // A day is the same everywhere.
                .environment(\.timeZone, .gmt)
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("calendar-\(identifier)")
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            Button {
                if !isOpen, text.isBlank, startsToday { text = Day.today(in: .current).text }
                withAnimation { isOpen.toggle() }
            } label: {
                PickLabel(name: name, value: shown, symbol: "calendar", arrow: isOpen ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityValue(Text(verbatim: shown))
            .accessibilityHint(rows.model.isSuggested(field) ? Text(.Camera.suggested) : Text(verbatim: ""))
            .accessibilityIdentifier(identifier)
            if !text.isBlank {
                Button {
                    text = ""
                    withAnimation { isOpen = false }
                } label: {
                    Label(.Shell.clear, systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.brandMuted)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("clear-\(identifier)")
            }
        }
    }

    /// A draft can have a text that is no day.
    private var shown: String { text.isBlank ? String(localized: .Items.noValue) : Day(text)?.shown ?? text }

    private var day: Binding<Date> {
        Binding { (Day(text) ?? .today(in: .current)).start } set: { text = Day(utc: $0).text }
    }
}
