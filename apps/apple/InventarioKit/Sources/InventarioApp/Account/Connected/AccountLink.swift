import InventarioCore
import Observation

/// Owns one visit. A page that has closed cannot show a late result on the next visit.
@Observable
final class AccountLink {
    enum Step { case browsing, finishing }

    private(set) var step: Step?
    private(set) var failure: Failure?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var visit = 0

    typealias Link = (SignInProvider, @MainActor @Sendable () throws -> Void) async throws -> Void

    func start(
        _ provider: SignInProvider, link: @escaping Link, done: @escaping (Failure?) async -> Void
    ) {
        guard step == nil else { return }
        visit += 1
        let current = visit
        step = .browsing
        failure = nil
        task = Task { [weak self] in
            var refusal: Failure?
            do {
                try Task.checkCancellation()
                try await link(provider) { [weak self] in
                    guard let self, self.visit == current else { throw CancellationError() }
                    self.step = .finishing
                }
            } catch is CancellationError {
                if self?.visit == current { self?.step = nil }
                return
            } catch {
                refusal = error as? Failure ?? .unexpected
            }
            guard let self, visit == current else { return }
            failure = refusal
            await done(refusal)
            guard visit == current else { return }
            step = nil
            task = nil
        }
    }

    func cancel() {
        guard step == .browsing else { return }
        leave()
        failure = .ssoCanceled
    }

    func leave() {
        visit += 1
        if step == .browsing { task?.cancel() }
        task = nil
        step = nil
        failure = nil
    }
}
