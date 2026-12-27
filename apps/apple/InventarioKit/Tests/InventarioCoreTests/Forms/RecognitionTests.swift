import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import InventarioCore

/// What goes to the recognition of the server, and what its answers mean.
@Suite(.timeLimit(.minutes(5)))
struct RecognitionTests {
    private struct Part {
        let name: String
        let type: String
        let content: Data
    }

    private func parts(of request: StubServer.Request) -> [Part] {
        let mark = request.body.prefix { $0 != 13 }
        var rest = request.body[...]
        var parts: [Part] = []
        while let start = rest.firstRange(of: mark), let head = rest[start.upperBound...]
            .firstRange(of: Data("\r\n\r\n".utf8)),
            let end = rest[head.upperBound...].firstRange(of: Data("\r\n".utf8) + mark) {
            let text = String(bytes: rest[start.upperBound..<head.lowerBound], encoding: .utf8) ?? ""
            #expect(text.contains("name=\"photos\""))
            parts.append(Part(
                name: text.components(separatedBy: "filename=\"").last?.components(separatedBy: "\"").first ?? "",
                type: text.components(separatedBy: "Content-Type: ").last ?? "",
                content: Data(rest[head.upperBound..<end.lowerBound])
            ))
            rest = rest[(end.lowerBound + 2)...]
        }
        return parts
    }

    private func size(of picture: Data) throws -> [Int] {
        let source = try #require(CGImageSourceCreateWithData(picture as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return [image.width, image.height]
    }

    @Test
    func picturesGoAsSmallUprightCopies() async throws {
        let bench = try await FormBench()
        bench.world.recognizes(#""name": {"value": "Drill", "confidence": 0.9}"#)
        let user = try await FormUser.new(at: bench, name: "")
        // The phone was held upright.
        try user.add(Picture.jpeg(width: 4032, height: 3024, orientation: 6), name: "Photo.jpg", type: "image/jpeg")
        try user.add(Picture.data(.png, width: 40, height: 30), name: "Label.png", type: "image/png")
        try user.add("%PDF", name: "Receipt.pdf", type: "application/pdf")

        let products = try await user.recognize()

        #expect(products.map(\.name) == ["Drill"])
        #expect(bench.requests() == ["POST scan"])
        let sent = parts(of: try #require(bench.server.requests.first))
        #expect(sent.map(\.name) == ["Photo.jpg", "Label.jpg", "Receipt.pdf"])
        #expect(sent.map(\.type) == ["image/jpeg", "image/jpeg", "application/pdf"])
        #expect(try size(of: sent[0].content) == [1536, 2048])
        #expect(try size(of: sent[1].content) == [40, 30])
        #expect(sent[2].content == Data("%PDF".utf8))
        // The form still has the originals.
        let original = try Data(contentsOf: user.copy.file(user.form.files[0].id))
        #expect(try size(of: original) == [4032, 3024])
    }

    @Test
    func onlyFiveFilesOfTheRightTypesGo() async throws {
        let bench = try await FormBench()
        bench.world.recognizes()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("text", name: "Notes.txt", type: "text/plain")
        try user.add("moving", name: "Moving.gif", type: "image/gif")
        for number in 1...6 { try user.add("%PDF", name: "\(number).pdf", type: "application/pdf") }

        #expect(try await user.recognize().isEmpty)

        let sent = parts(of: try #require(bench.server.requests.first))
        #expect(sent.map(\.name) == ["1.pdf", "2.pdf", "3.pdf", "4.pdf", "5.pdf"])
    }

    /// A document cannot become smaller.
    @Test
    func aDocumentOfMoreThanTenMegabytesStaysHere() async throws {
        let bench = try await FormBench()
        bench.world.recognizes()
        let user = try await FormUser.new(at: bench, name: "")
        let limit = 10 << 20
        try user.add(Data(count: limit + 1), name: "Manual.pdf", type: "application/pdf")

        await #expect(throws: Failure.tooLarge) { try await user.recognize() }
        #expect(bench.requests().isEmpty)

        try user.add(Data(count: limit), name: "Receipt.pdf", type: "application/pdf")
        _ = try await user.recognize()
        #expect(parts(of: try #require(bench.server.requests.first)).map(\.name) == ["Receipt.pdf"])
    }

    @Test(arguments: [
        (400, .invalidFields), (403, .forbidden), (413, .tooLarge), (415, .scanFailed), (422, .scanFailed),
        (429, .rateLimited), (500, .server), (502, .scanFailed), (503, .scanUnavailable), (504, .scanFailed)
    ] as [(Int, Failure)])
    func theStatusSaysWhatIsWrong(status: Int, failure: Failure) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("%PDF", name: "Receipt.pdf", type: "application/pdf")
        bench.world.next("POST scan", .refusal(status))

        await #expect(throws: failure) { try await user.recognize() }
    }

    @Test
    func aServerWithoutRecognitionSaysSo() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("%PDF", name: "Receipt.pdf", type: "application/pdf")

        await #expect(throws: Failure.scanUnavailable) { try await user.recognize() }
    }

    // MARK: - All products

    @Test
    func theServerGetsTheFilesOfAReviewOnce() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        for number in 1...6 { try user.add("page \(number)", name: "\(number).pdf", type: "application/pdf") }
        bench.world.next("POST sessions", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.startReview() }

        // The app has ended in the meantime.
        let review = try await user.restarted().startReview()

        #expect(review == "review-\(user.form.draftKey)")
        #expect(bench.world.files.count == 6)
        #expect(bench.world.files.allSatisfy { $0.links.isEmpty })
        // The server reads at most five files together.
        #expect(bench.world.reviews.count == 1)
        #expect(bench.world.reviews.first?.map(\.count) == [5, 1])
        #expect(bench.world.items.isEmpty && bench.world.drafts.isEmpty)
    }

    /// A file that arrived although its answer got lost is not sent again.
    @Test
    func aLostAnswerToAFileMakesNoSecondOne() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("page", name: "1.pdf", type: "application/pdf")
        bench.world.next("POST file", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.startReview() }

        _ = try await user.startReview()

        #expect(bench.world.files.count == 1)
    }

    /// The server would refuse the review, and the files would be there for nothing.
    @Test
    func aFileThatIsTooLargeStopsAReviewFirst() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("page", name: "1.pdf", type: "application/pdf")
        try user.add(Data(count: 10 << 20 + 1), name: "2.pdf", type: "application/pdf")

        await #expect(throws: Failure.tooLarge) { try await user.startReview() }
        #expect(bench.requests().isEmpty)
    }

    @Test(arguments: [(409, .rateLimited), (503, .scanUnavailable), (422, .scanFailed)] as [(Int, Failure)])
    func aReviewCanBeRefused(status: Int, failure: Failure) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench, name: "")
        try user.add("page", name: "1.pdf", type: "application/pdf")
        bench.world.next("POST sessions", .refusal(status))

        await #expect(throws: failure) { try await user.startReview() }
    }
}
