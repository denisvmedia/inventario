import InventarioCore

final class DownloadVectors: VectorRunner {
    override static var file: String { "download-urls.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        VectorValue(try Endpoint(vector.text("server")).download(vector.text("link"))?.absoluteString)
    }
}
