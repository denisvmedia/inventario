import InventarioCore
import Observation

/// What the screens around an item tell each other. A route has ids only.
@Observable
final class ItemMemory {
    /// The row that the last item was opened from. Its page shows what the row has until the server has answered.
    @ObservationIgnored var opened: ListedItem?
    /// The photo of an item that was in sight last, on its page or in the viewer. The page shows it when it comes back.
    var photos: [Item.ID: Attachment.ID] = [:]
    /// The cover of an item whose photos are open in the viewer.
    var covers: [Item.ID: Attachment.ID] = [:]
    /// Where the viewer has come from and goes back to.
    let sources = ViewerSources()
}
