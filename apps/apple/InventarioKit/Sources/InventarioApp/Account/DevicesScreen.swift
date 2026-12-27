import InventarioCore
import SwiftUI

/// What the pages about devices and sign-ins ask the server for.
protocol DeviceService: Sendable {
    func devices() async throws -> [Device]
    func signOut(_ device: Device.ID) async throws
    func signOutOthers(keeping device: Device.ID) async throws
    func signInHistory() async throws -> [SignInEvent]
}

extension Connection: DeviceService {}

/// Where the account is signed in.
struct DevicesScreen: View {
    @State private var loader: PageLoader<[Device]>
    @State private var submission = Submission()
    @State private var question: Question?
    private let workspace: Workspace
    private let service: any DeviceService

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any DeviceService = workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.devices() })
    }

    var body: some View {
        AccountPage(title: .Account.sessions, workspace: workspace, loader: loader) { devices in
            let others = devices.filter { !$0.isThisOne }
            let present = devices.first(where: \.isThisOne)
            Section {
                ForEach(devices) { device in
                    DeviceRow(device: device) { question = signOut(device) }
                }
            }
            if let present, !others.isEmpty {
                Section {
                    Button(.Account.endOtherSessions, role: .destructive) { question = signOutOthers(than: present) }
                        .accessibilityIdentifier("end-other-sessions")
                }
            }
        }
        .disabled(submission.isBusy)
        .asks($question, with: submission)
    }

    private func signOut(_ device: Device) -> Question {
        Question(
            title: .Account.endSession, text: String(localized: .Account.endSessionConfirmation(device.title)),
            button: .Account.endSession
        ) {
            try await service.signOut(device.id)
            await loader.load()
        }
    }

    private func signOutOthers(than device: Device) -> Question {
        Question(
            title: .Account.endOtherSessions, text: String(localized: .Account.endOtherSessionsConfirmation),
            button: .Account.endSession
        ) {
            try await service.signOutOthers(keeping: device.id)
            await loader.load()
        }
    }
}

private struct DeviceRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let device: Device
    let signOut: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: device.title)
                    Text(verbatim: detail).font(.note).foregroundStyle(.brandMuted)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(.tint)
            }
            .labelStyle(.row)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(device.isThisOne ? "this-device" : "device")
            if !device.isThisOne {
                Button(.Account.endSession, role: .destructive, action: signOut)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: "\(String(localized: .Account.endSession)), \(device.title)"))
                    .accessibilityIdentifier("end-session")
            }
        }
    }

    private var detail: String {
        device.isThisOne ? String(localized: .Account.thisDevice) : .lines(device.signedIn?.moment, device.address)
    }

    /// The name is made by the core, from what the device says about itself.
    private var symbol: String {
        let name = device.name
        if name.contains("iPad") { return "ipad" }
        if name.contains("iPhone") { return "iphone" }
        return name.contains("Android") ? "candybarphone" : "desktopcomputer"
    }
}

extension Device {
    /// The name that the person reads.
    var title: String { name.isBlank ? String(localized: .Account.unknownDevice) : name }
}

extension String {
    /// What is known, in one line.
    static func facts(_ facts: String?...) -> String { join(facts, with: " · ") }

    /// What is known, with a line for each.
    static func lines(_ lines: String?...) -> String { join(lines, with: "\n") }

    private static func join(_ facts: [String?], with separator: String) -> String {
        facts.compactMap(\.self).filter { !$0.isBlank }.joined(separator: separator)
    }
}

extension Date {
    /// The day and the time, as the person reads them.
    var moment: String { formatted(date: .abbreviated, time: .shortened) }
}
