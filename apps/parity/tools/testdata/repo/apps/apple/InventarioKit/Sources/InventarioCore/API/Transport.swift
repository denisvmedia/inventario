struct APIOperation {
    init(_ method: Method, _ path: String) {}
}

struct APIClient {
    func send(_ operation: APIOperation) async throws -> Data { try await session.data(for: URLRequest(url: operation.url)) }
}
