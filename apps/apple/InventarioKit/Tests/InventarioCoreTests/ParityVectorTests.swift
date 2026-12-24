import Foundation
import Testing

/// Runs the rules that both mobile apps follow against the cases in apps/parity/vectors.
struct ParityVectorTests {
    /// One test for the manifest and all runners: a second one could be disabled without anybody noticing.
    @Test
    func theAppAnswersEveryCaseOfTheManifest() throws {
        let mistakes = try ParityVectors().mistakes(runners: ParityVectors.runners)

        #expect(mistakes.isEmpty, "\(mistakes.joined(separator: "\n"))")
    }
}

/// The checks themselves, with a folder that has a mistake of each kind.
struct ParityVectorSampleTests {
    private static let done = #"{"sums.json": {"android": "done", "apple": "done"}}"#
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

    /// The mistakes in a folder that has the manifest and the file sums.json with these cases.
    private func mistakes(
        _ manifest: String = done, sums: String = sums, runners: [ParityVectors.Runner]
    ) throws -> [String] {
        let directory = URL.temporaryDirectory.appending(path: "vectors-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(sums.utf8).write(to: directory.appending(path: "sums.json"))
        try Data(manifest.utf8).write(to: directory.appending(path: ParityVectors.manifest))
        return try ParityVectors(directory: directory).mistakes(runners: runners)
    }

    private func mistakes(answer: @escaping ParityVectors.Answer) throws -> [String] {
        try mistakes(runners: [.init(file: "sums.json", answer: answer)])
    }

    @Test
    func aFileThatIsDoneHasARunner() throws {
        let withRunner = try mistakes(answer: add)
        let without = try mistakes(runners: [])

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
    func everyCaseNeedsTheRightAnswer() throws {
        let partial = try mistakes { vector in
            if vector.name == "none" { throw vector.unknownRule }
            return try add(vector)
        }
        let wrong = try mistakes { .number(try add($0) == .null ? 0 : 4) }

        #expect(partial == [#"sums.json: "none": the runner failed with: there is no runner for the rule """#])
        #expect(wrong == [#"sums.json: "none": expected null, got 0"#, #"sums.json: "small": expected 3, got 4"#])
    }

    @Test
    func aMisspelledNameIsNoticed() throws {
        let sums = """
            {"cases": [{"name": "nested", "expect": null, "input": {
              "wrod": 1, "form": {"name": "x", "serail": "7", "more": {"tgas": []}},
              "lines": [{"key": "a"}, {"key": "b", "limt": 3}], "answer": {"new": 1}
            }}]}
            """
        let found = try mistakes(sums: sums, runners: [.init(file: "sums.json") { vector in
            let form = try vector.part("form")
            _ = try form.text("name") + (form.has("serial") ? form.text("serial") : "")
            _ = try vector.part("form").part("more").has("tags")
            _ = try vector.parts("lines").map { try $0.text("key") }
            _ = try vector.raw("answer")
            return .null
        }])

        #expect(found == [
            #"sums.json: "nested": the runner does not use wrod, form.serail, form.more.tgas, lines[1].limt"#
        ])
    }

    @Test
    func everyValueOfAListNeedsACase() throws {
        let sums = #"{"cases": [{"name": "a", "input": {"failure": "Network"}, "expect": "Network"}]}"#
        let answer: ParityVectors.Answer = { .text(try $0.text("failure")) }
        let complete = try mistakes(
            sums: sums, runners: [.init(file: "sums.json", every: ["failure": ["Network"]], answer: answer)])
        let incomplete = try mistakes(
            sums: sums, runners: [.init(file: "sums.json", every: ["failure": ["Network", "Storage"]], answer: answer)])

        #expect(complete == [])
        #expect(incomplete == ["sums.json: there is no case with the failure Storage"])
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

    @Test
    func textsAreComparedByCodePoints() {
        let (composed, decomposed) = ("\u{e9}", "e\u{301}")
        let found = VectorValue.text(composed).difference(to: .text(decomposed))

        #expect(composed == decomposed)
        #expect(VectorValue.text(composed) == .text("\u{e9}"))
        #expect(VectorValue.list([.text(composed)]) != .list([.text(decomposed)]))
        #expect(VectorValue.object([composed: .null]) != .object([decomposed: .null]))
        #expect(found?.hasSuffix(", which looks the same and has other code points") == true)
    }
}
