import InventarioCore
import UIKit

extension Connections {
    /// The connections of the app on this device, kept in the Keychain. Each call for a plane returns the same ones.
    @MainActor
    public static func ofThisApp(plane: Plane) -> Connections {
        #if DEBUG
        // A test starts the app with this argument to get it as it is after its installation.
        if ProcessInfo.processInfo.arguments.contains("-inventario-reset") {
            forgetInstallation()
            UserDefaults.standard.removeObject(forKey: ListShape.key)
            UserDefaults.standard.removeObject(forKey: ListShape.keyOfFiles)
            UserDefaults.standard.removeObject(forKey: AppTheme.key)
        }
        #endif
        let device: AppClient.Device = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        return stored(on: plane, client: AppClient(device: device))
    }
}
