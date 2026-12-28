/// A keeper that decides who may sign in.
protocol SignInKeeper: SessionKeeper {
    /// The answer can take as long as a person thinks about it. When its task is canceled, nobody waits for it.
    func admits(_ account: Account, to connection: Connection) async -> Bool
}

/// A sign-in that the app may have to refuse, although the server has taken it.
extension Connection {
    /// Asks the keeper about the account of a new session. The question ends when the sign-in is canceled and when the
    /// connection closes. A session that is not admitted ends on the server, and whoever waits for the answer does not
    /// wait for that.
    func admits(_ session: Session) async -> Bool {
        guard let keeper = keeper as? any SignInKeeper else { return true }
        let question = Task {
            if await keeper.admits(session.account, to: self), isOpen, !Task.isCancelled { return true }
            refusal = Task {
                calls.begin()
                defer { calls.end() }
                try? await revoke(session)
            }
            return false
        }
        admission = question
        defer { admission = nil }
        return await withTaskCancellationHandler {
            await question.value
        } onCancel: {
            question.cancel()
        }
    }

    func refusalEnds() async {
        _ = await admission?.value
        await refusal?.value
    }

    /// Ends a session on the server.
    func revoke(_ session: Session) async throws {
        let operation = session.refresh == nil ? OfficeCalls.stopActing : plane.logout
        var call = Call(method: operation.method, url: try endpoint.api(operation), patience: .session)
        call.headers = headers(for: call.method, as: session)
        // Nobody would notice that it was lost on a dead connection.
        _ = try await transport.sendAlone(call)
    }
}
