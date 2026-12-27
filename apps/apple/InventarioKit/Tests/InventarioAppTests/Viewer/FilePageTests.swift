import Foundation
import PDFKit
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FilePageTests {
    private let files = StubViewerFiles()

    private func page(_ type: String, title: String = "File") throws -> FilePage {
        FilePage(try .sample("a", type: type, title: title), from: files)
    }

    @Test(arguments: [
        ("image/jpeg", PageKind.photo), ("image/heic", .photo), ("application/pdf", .pdf), ("text/plain", .text),
        ("text/csv", .text), ("application/json", .text), ("application/msword", .office),
        ("application/vnd.openxmlformats-officedocument.wordprocessingml.document", .office),
        ("application/vnd.ms-excel", .office), ("application/vnd.ms-powerpoint", .office),
        ("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", .office),
        ("application/vnd.openxmlformats-officedocument.presentationml.presentation", .office),
        ("video/mp4", .media), ("video/quicktime", .media), ("video/x-msvideo", .media), ("video/avi", .media),
        ("audio/mpeg", .media), ("audio/mp3", .media), ("audio/wav", .media), ("audio/x-wav", .media),
        ("application/zip", .other), ("application/x-nobody-knows", .other), ("", .other)
    ])
    func theTypeDecidesHowAFileIsShown(type: String, kind: PageKind) throws {
        #expect(PageKind(try .sample("a", type: type, title: "File")) == kind)
    }

    @Test
    func aPhotoIsSharpOnlyWhileItIsInSight() async throws {
        let page = try page("image/jpeg")

        page.approach()
        try await wait { page.picture != nil }
        #expect(page.picture?.width == 4)
        #expect(files.now.calls.isEmpty)

        page.open()
        try await wait { page.picture?.width == 32 }

        page.leave()
        #expect(page.picture?.width == 4)
        page.open()
        try await wait { page.picture?.width == 32 }
        #expect(files.now.calls == ["photo a", "photo a"])
    }

    @Test
    func aPageThatIsLeftLoadsNoMore() async throws {
        let hold = Hold()
        files.change { $0.hold = hold.wait }
        let page = try page("image/jpeg")
        page.open()
        try await wait { files.now.calls == ["photo a"] }

        page.leave()
        hold.end()
        try await Task.sleep(for: .milliseconds(50))

        #expect(page.content == nil)
        #expect(page.failure == nil)
        #expect(!page.isLoading)
    }

    @Test
    func aFailedDownloadCanBeTriedAgainAndKeepsTheSmallPicture() async throws {
        files.change { $0.failure = .network }
        var missed: [Failure] = []
        let page = FilePage(try .sample("a"), from: files) { missed.append($0) }
        page.open()
        try await wait { page.failure != nil }
        #expect(page.failure == .network)
        #expect(missed == [.network])
        try await wait { page.picture != nil }

        files.change { $0.failure = nil }
        page.retry()
        #expect(page.failure == nil)
        try await wait { page.picture?.width == 32 }
    }

    /// The system can name a picture that it cannot read.
    @Test
    func aPhotoThatIsNoneHasNoPreview() async throws {
        files.change { $0.photo = .failure(.unexpected) }
        let page = try page("image/jpeg")
        page.open()
        try await wait { page.hasNothing }
        #expect(page.failure == nil)
    }

    @Test
    func aDamagedPDFHasNoPreview() async throws {
        files.change { $0.content = Data("%PDF-1.7 and nothing else".utf8) }
        let page = try page("application/pdf")
        page.open()
        try await wait { page.hasNothing }
    }

    @Test
    func aPDFOpens() async throws {
        let sheet = CGRect(x: 0, y: 0, width: 100, height: 100)
        let content = UIGraphicsPDFRenderer(bounds: sheet).pdfData { $0.beginPage() }
        files.change { $0.content = content }
        let page = try page("application/pdf")
        page.open()
        try await wait { page.content != nil }
        guard case .pdf(let document) = page.content else {
            Issue.record("It is no PDF")
            return
        }
        #expect(document.pageCount == 1)
    }

    /// Another process draws the file. The page tells that something is on its way until it is there.
    @Test
    func anOfficeFileIsLoadingUntilItIsDrawn() async throws {
        let page = try page("application/msword")
        page.open()
        try await wait { page.content != nil }
        #expect(page.isLoading)
        page.draw()
        #expect(!page.isLoading)

        // It is still there after a swipe to the next file and back.
        page.leave()
        page.open()
        #expect(!page.isLoading)
        #expect(files.now.calls == ["copy a"])

        page.forget()
        page.open()
        try await wait { page.content != nil }
        #expect(page.isLoading)
    }

    @Test
    func aDamagedOfficeFileHasNoPreview() async throws {
        let page = try page("application/msword")
        page.open()
        try await wait { page.content != nil }
        page.refuse()
        #expect(page.hasNothing)
        #expect(!page.isLoading)
        #expect(page.failure == nil)
    }

    @Test(arguments: ["video/mp4", "video/avi", "audio/mpeg", "audio/wav"])
    func aFilmOrASoundThatCannotBePlayedHasNoPreview(type: String) async throws {
        files.change { $0.content = OfficeSample.damaged }
        let page = try page(type)
        page.open()
        try await wait { page.content != nil }
        #expect(page.hasNothing)
    }

    @Test
    func aSoundOpens() async throws {
        files.change { $0.content = SoundSample.tone }
        let page = try page("audio/wav")
        page.open()
        try await wait { page.content != nil }
        #expect(!page.hasNothing)
        #expect(page.isLoading)
        page.draw()
        #expect(!page.isLoading)
    }

    /// Each letter has two bytes, and the last one of the file is cut in half.
    @Test
    func aLongTextShowsItsBeginning() async throws {
        let content = Data(String(repeating: "я", count: 900_000).utf8).dropLast()
        files.change { $0.content = content }
        let page = try page("text/plain")
        page.open()
        try await wait { page.content != nil }
        guard case .text(let text) = page.content else {
            Issue.record("It is no text")
            return
        }
        #expect(text.count == 400_000)
        #expect(!text.contains("\u{FFFD}"))
    }

    /// The disk of a phone must not fill up with files that somebody has looked at.
    @Test
    func aCopyIsGoneWithItsPage() async throws {
        files.change { $0.content = SoundSample.tone }
        let page = try page("audio/wav")
        page.open()
        try await wait { page.content != nil }
        #expect(files.now.copies.count == 1)

        // The sound stops, and its file stays for the way back.
        page.leave()
        #expect(page.content == nil)
        page.open()
        try await wait { page.content != nil }
        #expect(files.now.calls == ["copy a"])

        page.close()
        #expect(files.now.copies.isEmpty)
    }

    @Test
    func aCopyThatComesTooLateIsDiscarded() async throws {
        let hold = Hold()
        let page = try page("video/mp4")
        page.open()
        files.change { $0.hold = hold.wait }
        page.close()
        hold.end()
        try await Task.sleep(for: .milliseconds(50))
        #expect(files.now.copies.isEmpty)
        #expect(page.content == nil)
    }

    @Test
    func aFileWithoutAPreviewIsNotLoaded() async throws {
        let page = try page("application/zip")
        page.open()
        try await Task.sleep(for: .milliseconds(20))
        #expect(files.now.calls.isEmpty)
        #expect(!page.isLoading)
    }
}
