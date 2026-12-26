import InventarioCore
import Observation

/// The request of a form: whether it is under way, and why it was refused.
@Observable
public final class Submission {
    public private(set) var isBusy = false
    public private(set) var failure: Failure?

    public init() {}

    /// Runs one request at a time. `onSuccess` gets what it gives. A form shows `failure`. `onFailure` is for a request
    /// without a form, because its view can be gone when the answer comes.
    public func run<Answer>(
        _ request: @escaping () async throws -> Answer, onSuccess: @escaping (Answer) -> Void,
        onFailure: ((Failure) -> Void)? = nil
    ) {
        guard !isBusy else { return }
        failure = nil
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                onSuccess(try await request())
            } catch {
                failure = error as? Failure
                if let failure { onFailure?(failure) }
            }
        }
    }

    /// Forgets the refusal, when the person changes what they have entered.
    public func reset() {
        failure = nil
    }
}
