import Foundation
import ObjectiveC

/// The test vectors that the apps for Android and Apple share. apps/parity/README.md explains their format.
struct ParityVectors {
    typealias Answer = (VectorCase) throws -> VectorValue

    static let manifest = "manifest.json"
    private static let platform = "apple"

    /// The folder in the repository. It is outside the package, where a resource cannot be, and the core tests
    /// run on the Mac that has the sources.
    static let repository = URL(filePath: #filePath).appending(path: "../../../../../parity/vectors").standardized

    struct Runner {
        let file: String
        let answer: Answer
    }

    /// Every subclass of `VectorRunner` in this target.
    static var runners: [VectorRunner.Type] {
        objc_enumerateClasses(subclassing: VectorRunner.self)
            .compactMap { $0 as? VectorRunner.Type }
            .filter { $0 != VectorRunner.self }
            .sorted { $0.file < $1.file }
    }

    var directory = repository

    /// What a runner did with its file.
    struct Outcome {
        /// The names of the cases that got an answer, or that are for the other platform.
        var read: Set<String> = []
        var mistakes: [String] = []
    }

    func run(_ file: String, answer: Answer) throws -> Outcome {
        var outcome = Outcome()
        for entry in try load(VectorFile.self, from: file).cases {
            guard entry.platforms?.contains(Self.platform) ?? true else {
                outcome.read.insert(entry.name)
                continue
            }
            let vector = VectorCase(name: entry.name, rule: entry.rule ?? "", input: entry.input)
            do {
                let actual = try answer(vector)
                outcome.read.insert(entry.name)
                let mistake = vector.unused.isEmpty
                    ? entry.expect.difference(to: actual)
                    : "the runner does not use \(vector.unused.joined(separator: ", "))"
                if let mistake { outcome.mistakes.append("\"\(entry.name)\": \(mistake)") }
            } catch {
                outcome.mistakes.append("\"\(entry.name)\": the runner failed with: \(error)")
            }
        }
        return outcome
    }

    /// What the runners and the manifest say about each other.
    func mistakes(runners: [Runner]) throws -> [String] {
        let manifest = try load([String: [String: VectorValue]].self, from: Self.manifest)
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))
            .filter { $0.hasSuffix(".json") && $0 != Self.manifest }
        var found = files.subtracting(manifest.keys).map { "\($0) is in the directory and not in \(Self.manifest)" }
        found += Set(manifest.keys).subtracting(files).map { "\($0) is in \(Self.manifest) and not in the directory" }
        found += Set(runners.map(\.file)).subtracting(files).map { "\($0) has a runner and is not in the directory" }
        for file in files.intersection(manifest.keys) {
            let done = manifest[file]?[Self.platform] == .text("done")
            let own = runners.filter { $0.file == file }
            if done && own.isEmpty { found.append("\(file) is done and has no runner") }
            if !done && !own.isEmpty { found.append("\(file) has a runner and is still pending") }
            if own.isEmpty { continue }
            let read = try own.reduce(into: Set()) { try $0.formUnion(run(file, answer: $1.answer).read) }
            found += try load(VectorFile.self, from: file).cases.map(\.name).filter { !read.contains($0) }
                .map { "\(file): no runner read the case \"\($0)\"" }
        }
        return found.sorted()
    }

    private func load<Content: Decodable>(_ type: Content.Type, from file: String) throws -> Content {
        try JSONDecoder().decode(type, from: Data(contentsOf: directory.appending(path: file)))
    }
}

private struct VectorFile: Decodable {
    struct Case: Decodable {
        let name: String
        let rule: String?
        let input: [String: VectorValue]
        let expect: VectorValue
        let platforms: [String]?
    }

    let cases: [Case]
}
