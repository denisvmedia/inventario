import Network

/// Tells when a server that was out of reach may be in reach again.
struct NetworkWatch {
    /// One element for each return of the network, and for each change to another one without a gap, such as from
    /// cellular to Wi-Fi. The state at the start is none.
    func returns() -> AsyncStream<Void> {
        AsyncStream { returns in
            let monitor = NWPathMonitor()
            let last = LastStatus()
            monitor.pathUpdateHandler = { path in
                // Other parts of a path, such as the quality of the link, change all the time.
                let route = path.availableInterfaces.map(\.name) + path.gateways.map(\.debugDescription)
                if last.isReturn(path.status == .satisfied, by: route) { returns.yield() }
            }
            returns.onTermination = { _ in monitor.cancel() }
            // The handler runs only on this queue, one call after the other.
            monitor.start(queue: DispatchQueue(label: "network-watch"))
        }
    }
}

/// What the network was at the last call.
nonisolated final class LastStatus: @unchecked Sendable {
    private var wasThere = true
    private var route: [String]?

    func isReturn(_ isThere: Bool) -> Bool {
        defer { wasThere = isThere }
        return isThere && !wasThere
    }

    /// `route` names the way that the data takes. Another one counts as a return, too, but the first one does not.
    func isReturn(_ isThere: Bool, by route: [String]) -> Bool {
        defer { self.route = route }
        let isOther = isThere && self.route != nil && self.route != route
        return isReturn(isThere) || isOther
    }
}
