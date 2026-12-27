import InventarioCore
import SwiftUI

/// What the pages about the emails ask the server for.
protocol EmailService: Sendable {
    func emailSettings(in inventory: Inventory) async throws -> EmailSettings
    func turn(_ email: EmailSwitch, on isOn: Bool, in inventory: Inventory) async throws -> EmailSettings
    func set(_ time: LeadTime, to days: [Int], in inventory: Inventory) async throws -> EmailSettings
}

extension Connection: EmailService {}

/// The emails that the server sends to the person.
struct NotificationsScreen: View {
    /// The numbers that the person changes in a sheet.
    private struct Days: Identifiable {
        let time: LeadTime
        let numbers: [Int]

        var id: LeadTime { time }
    }

    @Environment(Home.self) private var home
    @Environment(Banners.self) private var banners: Banners?
    @State private var loader: PageLoader<EmailSettings>
    @State private var switches = InstantSwitches<EmailSwitch>()
    @State private var edited: Days?
    private let workspace: Workspace
    private let service: any EmailService

    init(_ workspace: Workspace, service: (any EmailService)? = nil) {
        self.workspace = workspace
        let service = service ?? workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.emailSettings(in: workspace.inventory) })
    }

    var body: some View {
        AccountPage(title: .Settings.notifications, workspace: workspace, loader: loader) { settings in
            let isOn = switches.isOn(.all, saved: settings.isOn(.all))
            Section {
                row(.all, isOn: settings.isOn(.all))
            } footer: {
                // The page is in the settings of one inventory.
                if home.hasSeveral { Text(.Inventory.notifyAllInventories).foregroundStyle(.brandMuted) }
            }
            Section {
                ForEach(EmailSwitch.allCases.filter { $0 != .all }, id: \.self) { email in
                    // Without the emails, the other switches are off for the eye only. The server keeps them.
                    row(email, isOn: isOn && settings.isOn(email))
                    if isOn, let time = email.leadTime, switches.isOn(email, saved: settings.isOn(email)) {
                        days(settings.days(time), time)
                    }
                }
                .disabled(!isOn)
            }
        }
        .tellsRefusals(of: switches)
        .sheet(item: $edited) { days in
            LeadTimeSheet(time: days.time, days: days.numbers) { new in
                try await service.set(days.time, to: new, in: workspace.inventory)
            } onSaved: { new in
                loader.take(new)
                banners?.show(.Account.changesSaved)
            }
        }
    }

    private func row(_ email: EmailSwitch, isOn: Bool) -> some View {
        InstantSwitch(
            title: email.title, hint: email.hint, id: email, isOn: isOn, switches: switches,
            identifier: "email-\(email)"
        ) { isOn in
            loader.take(try await service.turn(email, on: isOn, in: workspace.inventory))
        }
    }

    private func days(_ days: [Int], _ time: LeadTime) -> some View {
        Button {
            edited = Days(time: time, numbers: days)
        } label: {
            Text(days.isEmpty ? .Inventory.leadDefault : .Inventory.leadDays(days.listed))
                .multilineTextAlignment(.leading)
        }
        .accessibilityIdentifier("days-\(time)")
    }
}

/// Asks how many days before an event the server writes.
struct LeadTimeSheet: View {
    private enum Field {
        case days
    }

    private static let longestText = 40

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var text: String
    @State private var submission = Submission()
    private let start: String
    private let time: LeadTime
    private let save: ([Int]) async throws -> EmailSettings
    private let onSaved: (EmailSettings) -> Void

    init(
        time: LeadTime, days: [Int], save: @escaping ([Int]) async throws -> EmailSettings,
        onSaved: @escaping (EmailSettings) -> Void
    ) {
        self.time = time
        self.save = save
        self.onSaved = onSaved
        start = days.listed
        _text = State(initialValue: days.listed)
    }

    var body: some View {
        SheetPage(
            title: .Inventory.remindBefore, isBusy: submission.isBusy, isEdited: text != start,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(
                    .Inventory.daysBefore, text: Binding { text } set: { text = $0.cut(to: Self.longestText) },
                    prompt: time.most == 1 ? "3" : "30, 7, 1", hint: hint, focus: $focus, .days
                )
                // The pad with the numbers has no comma, and on an iPad it can cover the field.
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(send)
                .accessibilityIdentifier("days")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: send)
                .disabled(text == start && !submission.isBusy)
        }
        .onAppear { focus = .days }
        .onChange(of: text, submission.reset)
        // Return takes the keyboard away, and the person has to correct the numbers.
        .onChange(of: submission.failure) { if submission.failure == .invalidFields { focus = .days } }
    }

    private var hint: LocalizedStringResource {
        time.most == 1
            ? .Inventory.daysBeforeHint(time.longest) : .Inventory.daysBeforeListHint(time.most, time.longest)
    }

    private func send() {
        guard text != start else { return }
        submission.run { [time, text, save] in
            guard let days = time.days(in: text) else { throw Failure.invalidFields }
            return try await save(days)
        } onSuccess: { settings in
            dismiss()
            onSaved(settings)
        }
    }
}

extension [Int] {
    /// As the person enters them.
    fileprivate var listed: String { map(String.init).joined(separator: ", ") }
}

extension EmailSwitch {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .all: .Inventory.notifyEmail
        case .warranties: .Inventory.notifyWarranty
        case .maintenance: .Inventory.notifyMaintenance
        case .loans: .Inventory.notifyLoans
        case .reminders: .Inventory.notifyReminders
        case .summary: .Inventory.notifyDigest
        }
    }

    fileprivate var hint: LocalizedStringResource {
        switch self {
        case .all: .Inventory.notifyEmailHint
        case .warranties: .Inventory.notifyWarrantyHint
        case .maintenance: .Inventory.notifyMaintenanceHint
        case .loans: .Inventory.notifyLoansHint
        case .reminders: .Inventory.notifyRemindersHint
        case .summary: .Inventory.notifyDigestHint
        }
    }
}
