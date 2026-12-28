import InventarioCore
import SwiftUI

/// What the owner can change about the lock.
struct LockSettings: View {
    /// Why Face ID or Touch ID cannot be turned on.
    private enum Obstacle {
        case notEnrolled, denied
    }

    @Environment(\.openURL) private var openURL
    @State private var failure: LocalizedStringResource?
    @State private var obstacle: Obstacle?
    /// Whether the switch waits for the prompt of the system.
    @State private var isTurningOn = false
    let keeper: LockKeeper
    /// Lets the person choose a PIN.
    let choose: () -> Void
    let tell: (LocalizedStringResource) -> Void

    var body: some View {
        List {
            Group {
                Section {} header: {
                    Text(keeper.texts.about).font(.body).foregroundStyle(.brandMuted).textCase(nil)
                }
                if keeper.isOn { settings } else { start }
                if let failure { Section { ErrorText(failure) } }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(.Settings.appLock)
        .onChange(of: failure.map { String(localized: $0) }) { failure?.announce() }
        .alert(Text(obstacleTitle), isPresented: Binding { obstacle != nil } set: { if !$0 { obstacle = nil } }) {
            Button(.Common.lockOpenSettings) {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            Button(.Common.cancel, role: .cancel) {}
        } message: {
            Text(obstacle == .denied ? .Lock.lockBiometricsDeniedText(name) : .Lock.lockNoFingerprintText(name))
        }
    }

    private var start: some View {
        Section {
            MainButton(.Lock.lockSet, isBusy: false, action: choose)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder private var settings: some View {
        Section {
            Picker(selection: Binding { keeper.lock.minutes } set: { minutes in
                attempt { () throws(Failure) in try keeper.change(minutes: minutes) }
            }) {
                ForEach(LockRules.delays, id: \.self) { minutes in
                    Text(minutes == 0 ? .Lock.lockAtOnce : .Lock.minutes(minutes))
                }
            } label: {
                Label { Text(.Lock.lockAfter) } icon: { Image(systemName: "clock").foregroundStyle(Color.accentColor) }
                    .labelStyle(.row)
            }
            .tint(.brandMuted)
            .accessibilityIdentifier("lock-after")
            if let kind = keeper.biometricKind { biometrics(kind) }
        }
        Section {
            PageRow(.Lock.lockChange, symbol: "key", action: choose).accessibilityIdentifier("change-pin")
            Button(role: .destructive, action: turnOff) {
                Label(.Lock.lockOff, systemImage: "lock.open")
                    .labelStyle(.row)
                    .foregroundStyle(.brandDanger)
            }
            .accessibilityIdentifier("turn-off-lock")
        }
    }

    private func biometrics(_ kind: BiometricKind) -> some View {
        Toggle(isOn: Binding(get: { keeper.lock.usesBiometrics || isTurningOn }, set: turn)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.Lock.lockFingerprint(kind.name))
                    Text(.Lock.lockFingerprintHint(kind.name)).font(.note).foregroundStyle(.brandMuted)
                }
            } icon: {
                Image(systemName: kind.symbol).foregroundStyle(.tint)
            }
            .labelStyle(.row)
        }
        .tint(Color.accentColor)
        .accessibilityIdentifier("biometrics-switch")
    }

    private var name: String { (keeper.biometricKind ?? .face).name }

    private var obstacleTitle: LocalizedStringResource {
        obstacle == .denied ? .Lock.lockBiometricsDenied(name) : .Lock.lockNoFingerprint(name)
    }

    private func attempt(_ change: () throws(Failure) -> Void) {
        failure = nil
        do throws(Failure) { try change() } catch { failure = error.text }
    }

    private func turnOff() {
        attempt { () throws(Failure) in
            try keeper.remove()
            tell(.Lock.lockIsOff)
        }
    }

    private func turn(_ isOn: Bool) {
        guard isOn else {
            return attempt { () throws(Failure) in try keeper.turnOffBiometrics() }
        }
        failure = nil
        isTurningOn = true
        Task {
            defer { isTurningOn = false }
            do throws(Failure) {
                switch try await keeper.turnOnBiometrics() {
                case .match, .noMatch: break
                case .notEnrolled, .changed: obstacle = .notEnrolled
                case .denied: obstacle = .denied
                case .paused: failure = .Lock.lockBiometricsPaused(name)
                case .failed: failure = Failure.storage.text
                }
            } catch {
                failure = error.text
            }
        }
    }
}

extension LockKeeper {
    /// One line for the row in the settings.
    var summary: LocalizedStringResource {
        guard isOn else { return texts.whenOff ?? .Settings.lockSummaryOff }
        guard lock.usesBiometrics, let kind = biometricKind else { return .Lock.lockSummaryPin }
        return .Lock.lockSummaryBoth(kind.name)
    }
}

/// The row that leads to `AppLockPage` where a page has no `AppSettings`.
public struct LockRow: View {
    @Environment(LockKeeper.self) private var keeper: LockKeeper?

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(.Settings.appLock)
            Text(keeper?.summary ?? .Settings.lockSummaryOff).font(.note).foregroundStyle(.brandMuted)
        }
    }
}
