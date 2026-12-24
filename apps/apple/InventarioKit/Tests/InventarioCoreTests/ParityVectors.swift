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
        var every: [String: [String]] = [:]
        let answer: Answer
    }

    /// Every subclass of `VectorRunner` in this target.
    static var runners: [Runner] {
        objc_enumerateClasses(subclassing: VectorRunner.self)
            .compactMap { $0 as? VectorRunner.Type }
            .filter { $0 != VectorRunner.self }
            .map { Runner(file: $0.file, every: $0.every, answer: $0.answer) }
    }

    var directory = repository

    /// What is wrong with the manifest, the runners and their answers.
    func mistakes(runners: [Runner]) throws -> [String] {
        let manifest = try load([String: [String: VectorValue]].self, from: Self.manifest)
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))
            .filter { $0.hasSuffix(".json") && $0 != Self.manifest }
        var found = files.subtracting(manifest.keys).map { "\($0) is in the directory and not in \(Self.manifest)" }
        found += Set(manifest.keys).subtracting(files).map { "\($0) is in \(Self.manifest) and not in the directory" }
        found += Set(runners.map(\.file)).subtracting(files).map { "\($0) has a runner and is not in the directory" }
        for file in files {
            let done = manifest[file]?[Self.platform] == .text("done")
            let own = runners.filter { $0.file == file }
            if done && own.isEmpty { found.append("\(file) is done and has no runner") }
            if !done && !own.isEmpty && manifest[file] != nil {
                found.append("\(file) has a runner and is still pending")
            }
            for runner in own { found += try mistakes(of: runner).map { "\(file): \($0)" } }
        }
        return found.sorted()
    }

    private func mistakes(of runner: Runner) throws -> [String] {
        let vectors = try load(VectorFile.self, from: runner.file).cases
            .filter { $0.platforms?.contains(Self.platform) ?? true }
            .map { (expect: $0.expect, vector: VectorCase(name: $0.name, rule: $0.rule ?? "", input: $0.input)) }
        let answers = vectors.compactMap { expect, vector in
            mistake(in: vector, expecting: expect, answer: runner.answer).map { "\"\(vector.name)\": \($0)" }
        }
        return answers + runner.every.flatMap { name, values in
            Set(values).subtracting(vectors.compactMap { $0.vector.given(name) })
                .map { "there is no case with the \(name) \($0)" }
        }
    }

    private func mistake(in vector: VectorCase, expecting expect: VectorValue, answer: Answer) -> String? {
        do {
            let actual = try answer(vector)
            let unused = vector.unused
            guard unused.isEmpty else { return "the runner does not use \(unused.joined(separator: ", "))" }
            return expect.difference(to: actual)
        } catch {
            return "the runner failed with: \(error)"
        }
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
