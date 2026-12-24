import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

/// One operation of the server, with the path that `go/docs/swagger.json` gives it.
///
/// The parity check and the contract test read the declarations, so each is a constant with literal arguments in an
/// enum of its area, under `API/Operations/`:
///
///     enum Places {
///         static let list = APIOperation(.get, "/g/{groupSlug}/locations")
///     }
public struct APIOperation: Sendable, Hashable {
    public let method: HTTPMethod
    /// The path below `/api/v1`. A part in braces is a parameter.
    public let path: String

    public init(_ method: HTTPMethod, _ path: String) {
        self.method = method
        self.path = path
    }

    /// The parts of the path, with `parameters` in the place of the names in braces and in their order.
    func segments(_ parameters: [String]) throws(Failure) -> [String] {
        var left = parameters[...]
        var segments: [String] = []
        for part in path.split(separator: "/") {
            guard part.hasPrefix("{") else {
                segments.append(String(part))
                continue
            }
            guard let value = left.popFirst() else { throw .unexpected }
            segments.append(value)
        }
        guard left.isEmpty else { throw .unexpected }
        return segments
    }

    /// Whether these parts of a path are an address of this operation.
    func matches(_ segments: ArraySlice<String>) -> Bool {
        let parts = path.split(separator: "/")
        return parts.count == segments.count && zip(parts, segments).allSatisfy { part, segment in
            part.hasPrefix("{") ? !segment.isEmpty : part == segment
        }
    }
}
