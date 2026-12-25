import InventarioCore
import Observation

/// The files that are on their way to the server. Nothing sends files yet, so there are none.
@Observable
final class Uploads {
    static let ofThisApp = Uploads()

    /// How many files of the signed-in person are not on the server yet, also those that failed.
    private(set) var unsent = 0
    /// How many files the server or the network has refused for good.
    private(set) var failed = 0

    /// Drops the files of everybody else and returns how many there were.
    func keepOnly(_ kept: Set<Kept>) async -> Int { 0 }
}
