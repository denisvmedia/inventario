import InventarioCore

final class DeviceNameVectors: VectorRunner {
    override static var file: String { "device-names.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        VectorValue(DeviceName.of(agent: try vector.text("agent")))
    }
}
