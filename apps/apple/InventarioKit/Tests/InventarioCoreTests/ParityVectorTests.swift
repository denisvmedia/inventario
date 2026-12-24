import Foundation
import Testing

/// Runs the rules that both mobile apps follow against the cases in apps/parity/vectors.
struct ParityVectorTests {
    @Test(arguments: ParityVectors.runners)
    func theAppAnswersAsExpected(runner: VectorRunner.Type) throws {
        let mistakes = try ParityVectors().run(runner.file, answer: runner.answer).mistakes

        #expect(mistakes.isEmpty, "\(runner.file)\n\(mistakes.joined(separator: "\n"))")
    }

    @Test
    func everyFileAndCaseHasARunner() throws {
        let runners = ParityVectors.runners.map { ParityVectors.Runner(file: $0.file, answer: $0.answer) }
        let mistakes = try ParityVectors().mistakes(runners: runners)

        #expect(mistakes.isEmpty, "\(mistakes.joined(separator: "\n"))")
    }
}

/// The checks themselves, with a folder that has a mistake of each kind.
struct ParityVectorSampleTests {
    private static let sums = """
        {"description": "Sums.", "cases": [
          {"name": "small", "input": {"a": 1, "b": 2}, "expect": 3},
          {"name": "none", "input": {"a": 1, "b": null}, "expect": null},
          {"name": "elsewhere", "input": {"a": 1, "b": 2}, "expect": 4, "platforms": ["android"], "reason": "Sample."}
        ]}
        """

    private func add(_ vector: VectorCase) throws -> VectorValue {
        let first = try vector.number("a")
        return try vector.value("b") == .null ? .null : .number(first + vector.number("b"))
    }

    /// Calls `body` with a folder that has the file sums.json and the manifest.
    private func withSample<Result>(_ manifest: String, body: (ParityVectors) throws -> Result) throws -> Result {
        let directory = URL.temporaryDirectory.appending(path: "vectors-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(Self.sums.utf8).write(to: directory.appending(path: "sums.json"))
        try Data(manifest.utf8).write(to: directory.appending(path: ParityVectors.manifest))
        return try body(ParityVectors(directory: directory))
    }

    private func mistakes(_ manifest: String, runners: [ParityVectors.Runner]) throws -> [String] {
        try withSample(manifest) { try $0.mistakes(runners: runners) }
    }

    private func mistakes(answer: ParityVectors.Answer) throws -> [String] {
        try withSample("{}") { try $0.run("sums.json", answer: answer).mistakes }
    }

    @Test
    func aFileThatIsDoneHasARunner() throws {
        let manifest = #"{"sums.json": {"android": "done", "apple": "done"}}"#
        let withRunner = try mistakes(manifest, runners: [.init(file: "sums.json", answer: add)])
        let without = try mistakes(manifest, runners: [])

        #expect(withRunner == [])
        #expect(without == ["sums.json is done and has no runner"])
    }

    @Test
    func aFileThatWaitsHasNone() throws {
        let manifest = #"{"sums.json": {"android": "done", "apple": {"pending": 9}}}"#
        let withRunner = try mistakes(manifest, runners: [.init(file: "sums.json", answer: add)])
        let without = try mistakes(manifest, runners: [])

        #expect(withRunner == ["sums.json has a runner and is still pending"])
        #expect(without == [])
    }

    @Test
    func theManifestListsTheFolder() throws {
        let manifest = #"{"other.json": {"android": "done", "apple": "done"}}"#
        let found = try mistakes(manifest, runners: [.init(file: "third.json", answer: add)])

        #expect(found == [
            "other.json is in manifest.json and not in the directory",
            "sums.json is in the directory and not in manifest.json",
            "third.json has a runner and is not in the directory"
        ])
    }

    @Test
    func aCaseWithoutAnAnswer() throws {
        let partial: ParityVectors.Answer = { vector in
            if vector.name == "none" { throw vector.unknownRule }
            return try add(vector)
        }
        let manifest = #"{"sums.json": {"android": "done", "apple": "done"}}"#
        let unread = try mistakes(manifest, runners: [.init(file: "sums.json", answer: partial)])
        let failed = try mistakes(answer: partial)

        #expect(unread == [#"sums.json: no runner read the case "none""#])
        #expect(failed == [#""none": the runner failed with: there is no runner for the rule """#])
    }

    @Test
    func aWrongAnswer() throws {
        let right = try mistakes(answer: add)
        let wrong = try mistakes { .number(try add($0) == .null ? 0 : 4) }
        let careless = try mistakes { .number(try $0.number("a") + 2) }

        #expect(right == [])
        #expect(wrong == [#""small": expected 3, got 4"#, #""none": expected null, got 0"#])
        #expect(careless == [#""small": the runner does not use b"#, #""none": the runner does not use b"#])
    }

    @Test
    func valuesAreComparedInDepth() throws {
        let expected = try JSONDecoder().decode(VectorValue.self, from: Data(#"{"a": [1, "x"], "b": {"c": 5.0}}"#.utf8))
        let same: VectorValue = .object(["b": .object(["c": .number(5)]), "a": .list([.number(1), .text("x")])])

        #expect(expected.difference(to: same) == nil)
        #expect(expected.difference(to: .object(["a": .list([.text("x"), .number(1)]), "b": .null]))
            == #"a: expected [1, "x"], got ["x", 1]"#)
        #expect(VectorValue.object(["c": .flag(true)]).difference(to: .object([:])) == "c is missing")
        #expect(VectorValue.object([:]).difference(to: .object(["c": .flag(true)])) == "c is not expected")
    }
}
