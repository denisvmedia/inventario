import AuthenticationServices
import InventarioCore
import Synchronization

/// The sheet of the system for signing in on a web page. It has the cookies of Safari, so a person who is signed in to
/// the provider there has less to do.
struct ProviderSheet: WebSession {
    func open(_ address: URL, until scheme: String) async throws -> URL {
        let visit = try await ProviderVisit(to: address, until: scheme)
        let address = try await withTaskCancellationHandler {
            try await visit.end.value
        } onCancel: {
            Task { await visit.cancel() }
        }
        await visit.sheetIsGone()
        return address
    }
}

/// One use of the sheet.
@MainActor
private final class ProviderVisit: NSObject, ASWebAuthenticationPresentationContextProviding {
    let end = VisitEnd()
    private let window: UIWindow
    /// What was in front before the sheet came.
    private let front: UIViewController?
    private let session: ASWebAuthenticationSession

    init(to address: URL, until scheme: String) throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.compactMap(\.keyWindow).first else { throw Failure.unexpected }
        self.window = window
        front = window.front
        session = ASWebAuthenticationSession(url: address, callback: .customScheme(scheme)) { @Sendable [end] in
            end.set(Self.result(address: $0, error: $1))
        }
        super.init()
        session.presentationContextProvider = self
        guard session.start() else { throw Failure.unexpected }
    }

    func cancel() {
        // The system does not promise to tell about an end that the app has asked for.
        end.set(.failure(CancellationError()))
        session.cancel()
    }

    /// Waits until the sheet has left the screen, for two seconds at most. A field that gets the focus before that
    /// keeps it, but iOS does not open the keyboard for it.
    func sheetIsGone() async {
        for _ in 0..<40 where window.front !== front {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }

    private nonisolated static func result(address: URL?, error: (any Error)?) -> Result<URL, any Error> {
        if let address { return .success(address) }
        let isCanceled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
        return .failure(isCanceled ? Failure.ssoCanceled : .unexpected)
    }
}

extension UIWindow {
    /// The page that covers the others.
    fileprivate var front: UIViewController? {
        sequence(first: rootViewController) { $0?.presentedViewController }.prefix { $0 != nil }.compactMap(\.self).last
    }
}

/// How a visit has ended. The first end counts. The system can call from any thread.
private nonisolated final class VisitEnd: Sendable {
    private struct State {
        var result: Result<URL, any Error>?
        var waiter: CheckedContinuation<URL, any Error>?
    }

    private let state = Mutex(State())

    var value: URL {
        get async throws {
            try await withCheckedThrowingContinuation { continuation in
                let result = state.withLock { state in
                    if state.result == nil { state.waiter = continuation }
                    return state.result
                }
                if let result { continuation.resume(with: result) }
            }
        }
    }

    func set(_ result: Result<URL, any Error>) {
        let waiter = state.withLock { state in
            guard state.result == nil else { return CheckedContinuation<URL, any Error>?.none }
            state.result = result
            return state.waiter
        }
        waiter?.resume(with: result)
    }
}
