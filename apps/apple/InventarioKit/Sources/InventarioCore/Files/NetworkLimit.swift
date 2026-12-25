import Network

enum NetworkLimit {
    /// Whether the way to the internet has no data limit that the system knows of, neither one of the network, such as
    /// a mobile one, nor one that the person has set with Low Data Mode.
    static func isAbsent() async -> Bool {
        // The first path comes at once and says how it is now.
        for await path in NWPathMonitor() { return !path.isExpensive && !path.isConstrained }
        return false
    }
}
