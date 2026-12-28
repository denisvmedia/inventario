import InventarioCore
import SwiftUI

/// Switches that save at once. A switch moves when the person touches it, and goes back when that could not be saved.
/// The requests run one after another, because the next one can depend on the answer to the last one.
@Observable
final class InstantSwitches<ID: Hashable> {
    /// How long a switch stays where the person has put it. iOS 26 misses a value that changes and goes back in one
    /// update, and the switch would then show what is not saved.
    private static var shortestMove: Duration { .milliseconds(250) }

    /// The switch that has gone back last, and why.
    private(set) var refusal: (id: ID, failure: Failure)?
    /// Where the person has put the switches that are not saved yet.
    private var positions: [ID: Bool] = [:]
    @ObservationIgnored private var line: [(id: ID, save: (Bool) async throws -> Void)] = []
    @ObservationIgnored private var isSaving = false
    /// Tells the person about a failure after they have left the page. Nil as long as they are there.
    @ObservationIgnored var tellElsewhere: ((Failure) -> Void)?

    /// Whether the server has said something about every switch that the person has moved.
    var isSettled: Bool { positions.isEmpty }

    /// `saved` is what the server has.
    func isOn(_ id: ID, saved: Bool) -> Bool { positions[id] ?? saved }

    /// `save` also has to take over the answer of the server.
    func turn(_ id: ID, on isOn: Bool, save: @escaping (Bool) async throws -> Void) {
        refusal = nil
        positions[id] = isOn
        if !line.contains(where: { $0.id == id }) { line.append((id, save)) }
        guard !isSaving else { return }
        isSaving = true
        Task {
            while !line.isEmpty { await saveNext() }
            isSaving = false
        }
    }

    private func saveNext() async {
        let (id, save) = line.removeFirst()
        guard let isOn = positions[id] else { return }
        let start = ContinuousClock.now
        var failure: Failure?
        do {
            try await save(isOn)
        } catch {
            failure = error as? Failure
            try? await Task.sleep(until: start + Self.shortestMove)
        }
        // The person has moved it again, so the next request counts.
        if line.contains(where: { $0.id == id }) { return }
        positions[id] = nil
        guard let failure else { return }
        refusal = (id, failure)
        tellElsewhere?(failure)
    }
}

/// A switch of `InstantSwitches`, with the reason below it when it has gone back.
struct InstantSwitch<ID: Hashable>: View {
    let title: LocalizedStringResource
    var hint: LocalizedStringResource?
    let id: ID
    /// What the server has.
    let isOn: Bool
    let switches: InstantSwitches<ID>
    let identifier: String
    let save: (Bool) async throws -> Void

    var body: some View {
        Toggle(isOn: Binding { switches.isOn(id, saved: isOn) } set: { switches.turn(id, on: $0, save: save) }) {
            Text(title)
            if let hint { Text(hint).foregroundStyle(.brandMuted) }
        }
        .tint(Color.accentColor)
        .accessibilityIdentifier(identifier)
        if let refusal = switches.refusal, refusal.id == id { ErrorText(refusal.failure.text) }
    }
}

extension View {
    /// Lets VoiceOver read why a switch of this page has gone back. A banner says it when the person has left the page.
    func tellsRefusals<ID>(of switches: InstantSwitches<ID>) -> some View {
        modifier(RefusalTeller(switches: switches))
    }
}

private struct RefusalTeller<ID: Hashable>: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    let switches: InstantSwitches<ID>

    func body(content: Content) -> some View {
        content
            .onChange(of: switches.refusal?.failure) { switches.refusal?.failure.text.announce() }
            .onAppear { switches.tellElsewhere = nil }
            .onDisappear { switches.tellElsewhere = { [banners] in banners?.show($0.text) } }
    }
}
