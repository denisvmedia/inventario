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
            for key in [
                ListShape.key, ListShape.keyInWideWindow, ListShape.keyOfFiles, ListShape.keyOfFilesInWideWindow,
                ItemList.keyOfGroups
            ] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            UserDefaults.standard.removeObject(forKey: AppTheme.key)
            // Most tests look for an item by its name, and groups by place would put it far below.
            if ProcessInfo.processInfo.arguments.contains("-inventario-flat-list") {
                UserDefaults.standard.set(false, forKey: ItemList.keyOfGroups)
            }
        }
        #endif
        let device: AppClient.Device = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        return stored(on: plane, client: AppClient(device: device))
    }

    #if DEBUG
    /// Signs in when a test has started the app with `-inventario-sign-in`, the address of a server, an email address
    /// and a password. When that fails, the app shows how far it has come.
    func signInForTest() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let name = arguments.firstIndex(of: "-inventario-sign-in"), name + 3 < arguments.count else { return }
        guard let endpoint = try? Endpoint(arguments[name + 1]) else { return }
        do {
            try await select(endpoint)
            guard let connection = active?.connection, connection.endpoint == endpoint else { return }
            _ = try await connection.login(email: arguments[name + 2], password: Secret(arguments[name + 3]))
        } catch {
            // Leave the app at the step that failed so the test can show it.
            return
        }
    }
    #endif
}
