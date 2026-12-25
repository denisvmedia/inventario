import Network

/// Tells when the device has a network again.
struct NetworkWatch {
    /// One element for each return of the network. The state at the start is none.
    func returns() -> AsyncStream<Void> {
        AsyncStream { returns in
            let monitor = NWPathMonitor()
            let last = LastStatus()
            monitor.pathUpdateHandler = { path in
                if last.isReturn(path.status == .satisfied) { returns.yield() }
            }
            returns.onTermination = { _ in monitor.cancel() }
            // The handler runs only on this queue, one call after the other.
            monitor.start(queue: DispatchQueue(label: "network-watch"))
        }
    }
}

/// Whether the network was there at the last call.
nonisolated final class LastStatus: @unchecked Sendable {
    private var wasThere = true

    func isReturn(_ isThere: Bool) -> Bool {
        defer { wasThere = isThere }
        return isThere && !wasThere
    }
}
