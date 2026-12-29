import InventarioApp
import InventarioCore
import SwiftUI

extension OfficeRow {
    /// Only a detail record names both flags. An incomplete reply cannot offer support access.
    var canActAsUser: Bool { self["is_active"].flag == true && !waiting && self["is_system_admin"].flag == false }
}

struct ActAsButton: View {
    @Environment(Office.self) private var office
    @State private var asking = false
    let user: OfficeRow

    var body: some View {
        if allowed {
            Button(.Acting.actAs, systemImage: "shield") { asking = true }
                .accessibilityIdentifier("act-as")
                .disabled(office.opening)
                .alert(Text(.Acting.actAs), isPresented: $asking) {
                    Button(.Acting.actAs) { Task { await start() } }
                    Button(.Shared.cancel, role: .cancel) {}
                } message: {
                    Text(.Acting.actAsText(user.person))
                }
        }
    }

    private var allowed: Bool {
        office.full && user.canActAsUser
    }

    private func start() async {
        guard allowed, !office.opening else { return }
        office.opening = true
        defer { office.opening = false }
        do {
            office.borrowed = try await office.connections.act(as: user.id, on: office.connection)
        } catch let failure as Failure {
            office.notice = failure.text
        } catch {
            // The operator signed out while the server was answering.
        }
    }
}

struct ActingView: View {
    let session: Borrowed
    let office: Office
    @State private var unsent = 0
    @State private var ending = false

    var body: some View {
        // A safeAreaInset on the tab view moves the list, but leaves its toolbar under End.
        VStack(spacing: 0) {
            ActingBanner(session: session) {
                Task {
                    unsent = await office.connections.unsentWhileActing()
                    if unsent == 0 { end() }
                }
            }
            BorrowedHome(session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .disabled(ending)
        .alert(Text(.Acting.actingEnd), isPresented: Binding {
            unsent > 0
        } set: { if !$0 { unsent = 0 } }) {
            Button(.Acting.actingEnd, role: .destructive, action: end)
            Button(.Shared.cancel, role: .cancel) {}
        } message: {
            Text(BorrowedHome.loss(unsent))
        }
        .task {
            for await state in await session.connections.updates() {
                guard case .active(let active) = state, active.account == nil else { continue }
                await office.connections.endActing(session)
                if active.hasEnded {
                    let lost = session.filesNotSent
                    office.expiryNotice = lost > 0 ? .Acting.filesNotSent(lost) : .Acting.actingExpired
                }
                office.borrowed = nil
                return
            }
        }
    }

    private func end() {
        ending = true
        Task { await office.connections.endActing(session) }
    }
}

private struct ActingBanner: View {
    let session: Borrowed
    let end: () -> Void
    @State private var now = ContinuousClock.now

    var body: some View {
        ActingStrip(name: session.account.displayName, countdown: countdown, end: end)
            .task {
                while !Task.isCancelled {
                    now = .now
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }

    private var countdown: String {
        let left = max(0, now.duration(to: session.until).components.seconds)
        return String(format: "%02lld:%02lld", left / 60, left % 60)
    }
}

struct ActingStrip: View {
    let name: String
    let countdown: String
    let end: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                shield
                VStack(alignment: .leading) {
                    identity
                    remaining
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                finish
            }
            // Give the name its own row before a long translation of End squeezes it out.
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    shield
                    identity
                }
                HStack(spacing: 4) {
                    remaining
                    Spacer(minLength: 0)
                    finish
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Color.brandSurface)
    }

    private var shield: some View {
        Image(systemName: "shield.fill").accessibilityHidden(true)
    }

    private var identity: some View {
        Text(.Acting.actingAs(name))
            .font(.subheadline.weight(.semibold))
            .lineLimit(3)
            .truncationMode(.middle)
            .accessibilityIdentifier("acting-as")
    }

    private var remaining: some View {
        Text(.Acting.actingLeft(countdown))
            .font(.footnote.monospacedDigit())
            .minimumScaleFactor(0.85)
            .accessibilityIdentifier("acting-left")
    }

    private var finish: some View {
        Button(.Acting.actingEnd, action: end)
            .buttonStyle(.borderedProminent)
            .fixedSize()
            .accessibilityIdentifier("end-acting")
    }
}
