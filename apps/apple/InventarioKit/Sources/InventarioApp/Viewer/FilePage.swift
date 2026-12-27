import AVFoundation
import CoreGraphics
import InventarioCore
import Observation
import PDFKit

/// How the viewer shows a file.
enum PageKind: Equatable {
    case photo, pdf, text
    /// A letter, a table or slides.
    case office
    /// A film or a sound.
    case media
    case other

    private static let officeTypes: Set<String> = [
        "application/msword", "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.ms-excel", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.ms-powerpoint", "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    ]

    init(_ file: Attachment) {
        if file.isPhoto {
            self = .photo
        } else if file.mimeType == "application/pdf" {
            self = .pdf
        } else if file.mimeType.hasPrefix("text/") || file.mimeType == "application/json" {
            self = .text
        } else if Self.officeTypes.contains(file.mimeType) {
            self = .office
        } else if file.mimeType.hasPrefix("video/") || file.mimeType.hasPrefix("audio/") {
            self = .media
        } else {
            self = .other
        }
    }
}

/// One file of the viewer, with what is loaded of it.
///
/// The viewer says when the page comes to rest and when it goes away. It is not a `task` of the view, because iOS 26
/// can leave out the last one of several that come at once, and the photo would stay blurred.
@Observable
final class FilePage {
    enum Content {
        case photo(CGImage)
        case pdf(PDFDocument)
        case text(String)
        case office(URL)
        case media(URL)
        /// The app cannot show it, although its type sounded like it.
        case nothing
    }

    /// The most characters of a text that the viewer shows.
    nonisolated static let longestText = 400_000

    let file: Attachment
    let kind: PageKind
    /// A small picture that stands in for a photo.
    private(set) var thumbnail: CGImage?
    private(set) var content: Content?
    private(set) var failure: Failure?
    /// How much of the file has arrived. Nil while nothing does.
    private(set) var arrived: Int?
    /// Whether an office file or a film can be seen. It takes time until its view shows something, and the first letter
    /// can take many seconds.
    private(set) var isDrawn = false
    /// Whether the page is in sight and at rest.
    private(set) var isOpen = false

    @ObservationIgnored private let files: any ViewerFiles
    @ObservationIgnored private let missed: (Failure) -> Void
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var previewing: Task<Void, Never>?
    @ObservationIgnored private var copy: URL?

    /// `missed` is told why a file could not be loaded, so that the page tries again when the server is in reach.
    init(_ file: Attachment, from files: any ViewerFiles, missed: @escaping (Failure) -> Void = { _ in }) {
        self.file = file
        self.files = files
        self.missed = missed
        kind = PageKind(file)
        thumbnail = file.isPhoto ? files.cached(file) : nil
    }

    /// The photo as sharp as it is there.
    var picture: CGImage? {
        if case .photo(let picture) = content { picture } else { thumbnail }
    }

    /// The file is there, and the app cannot show it.
    var hasNothing: Bool {
        if case .nothing = content { true } else { false }
    }

    var isLoading: Bool {
        guard isOpen, failure == nil, kind != .other else { return false }
        return switch content {
        case .office, .media: !isDrawn
        case .photo, .pdf, .text, .nothing: false
        case nil: true
        }
    }

    // MARK: - Coming and going

    /// The page is in sight or next to the one in sight.
    func approach() {
        guard kind == .photo, previewing == nil, content == nil else { return }
        previewing = Task {
            // The original comes in any case, and it says what is wrong.
            guard let picture = try? await files.thumbnail(of: file), !Task.isCancelled else { return }
            thumbnail = picture
        }
    }

    /// The page has come to rest.
    func open() {
        isOpen = true
        approach()
        guard content == nil, loading == nil, kind != .other else { return }
        failure = nil
        loading = Task { await load() }
    }

    /// Another page is in sight. This one keeps what it has, except a large photo and a film, which would go on.
    func leave() {
        isOpen = false
        loading?.cancel()
        (loading, arrived) = (nil, nil)
        switch content {
        case .photo, .media: content = nil
        default: break
        }
    }

    /// Frees the memory. The page loads again when it is in sight the next time.
    func forget() {
        leave()
        content = nil
    }

    /// The page is not even next to the one in sight.
    func close() {
        forget()
        previewing?.cancel()
        previewing = nil
        if let copy { files.discard(copy) }
        copy = nil
    }

    /// The view of the file shows something now.
    func draw() { isDrawn = true }

    /// The view of the file says that the file is damaged.
    func refuse() {
        switch content {
        case .office, .media: content = .nothing
        default: break
        }
    }

    func retry() {
        guard isOpen, failure != nil else { return }
        open()
    }

    // MARK: - Loading

    private func load() async {
        let watch = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                let bytes = files.arrivedBytes(of: file)
                if !Task.isCancelled, arrived != bytes { arrived = bytes }
            }
        }
        let result: Result<Content, any Error>
        do { result = .success(try await loaded()) } catch { result = .failure(error) }
        watch.cancel()
        // Another load can have begun after this one was canceled.
        guard !Task.isCancelled else { return }
        (arrived, loading, isDrawn) = (nil, nil, false)
        switch result {
        case .success(let content): self.content = content
        case .failure(Failure.unexpected) where kind == .photo: content = .nothing
        case .failure(let error):
            let reason = error as? Failure ?? .unexpected
            failure = reason
            missed(reason)
        }
    }

    private func loaded() async throws -> Content {
        if kind == .photo { return .photo(try await files.photo(of: file)) }
        let copy = try await copied()
        switch kind {
        case .pdf: return await Self.document(copy).map(Content.pdf) ?? .nothing
        case .text: return .text(try await Self.text(copy))
        case .office: return .office(copy)
        default: return await Self.canPlay(copy) ? .media(copy) : .nothing
        }
    }

    private func copied() async throws -> URL {
        if let copy { return copy }
        let new = try await files.copy(of: file)
        guard !Task.isCancelled else {
            files.discard(new)
            throw CancellationError()
        }
        copy = new
        return new
    }

    @concurrent
    private static func canPlay(_ file: URL) async -> Bool {
        (try? await AVURLAsset(url: file).load(.isPlayable)) ?? false
    }

    /// Nil for a file that is damaged. A document with a password is not: its page asks for it.
    @concurrent
    private static func document(_ file: URL) async -> sending PDFDocument? { PDFDocument(url: file) }

    /// The beginning of a text. The rest does not even come into the memory.
    @concurrent
    private static func text(_ file: URL) async throws -> String {
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            // A character has at most four bytes.
            let data = try handle.read(upToCount: 4 * longestText) ?? Data()
            // The last character can be cut in half, and a strict reading would refuse the whole text for it.
            // swiftlint:disable:next optional_data_string_conversion
            return String(String(decoding: data, as: UTF8.self).prefix(longestText))
        } catch {
            throw Failure.storage
        }
    }
}
