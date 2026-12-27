import Foundation

/// A file in the storage of the app that waits for its upload.
public struct StagedFile: Sendable, Hashable, Codable {
    public let url: URL
    /// The name that it gets on the server.
    public let title: String
    public let mimeType: String
    /// Whether it belongs to the documents. A photo can do that, too, such as one of a receipt.
    public let isDocument: Bool

    public init(_ url: URL, title: String, mimeType: String, isDocument: Bool) {
        self.url = url
        self.title = title
        self.mimeType = mimeType
        self.isDocument = isDocument
    }
}

/// A file that a person has picked. It is not the app's yet, and the access to it can end with the picker.
public struct PickedFile: Sendable {
    /// What the source knows about a file.
    public struct Label: Sendable {
        let name: String
        let mimeType: String

        /// `name` can be empty.
        public init(name: String, mimeType: String) {
            self.name = name
            self.mimeType = mimeType
        }

        /// The one of the same picture as a JPEG.
        fileprivate var ofJPEG: Label {
            let name = URL(filePath: name).deletingPathExtension().lastPathComponent
            return Label(name: self.name.isBlank ? "" : name + ".jpg", mimeType: "image/jpeg")
        }
    }

    /// Whether it comes from the camera or the photo library. Such a file can lack a name.
    let isPhoto: Bool
    /// Whether it belongs to the documents. A photo can do that, too, such as one of a receipt.
    let isDocument: Bool
    /// Puts a copy of the file at an address of the app. That can take a while: the file can still be in iCloud.
    let copy: @Sendable (URL) async throws -> Label
    /// Runs when the app has the copy for good, so that the original is no longer needed.
    public let taken: @Sendable () -> Void

    /// Everything that is no photo is a document, also when it is an image.
    public init(
        isPhoto: Bool, isDocument: Bool? = nil, copy: @escaping @Sendable (URL) async throws -> Label,
        taken: @escaping @Sendable () -> Void = {}
    ) {
        self.isPhoto = isPhoto
        self.isDocument = isDocument ?? !isPhoto
        self.copy = copy
        self.taken = taken
    }

    /// The same file, filed under the documents.
    public var asDocument: PickedFile { PickedFile(isPhoto: isPhoto, isDocument: true, copy: copy, taken: taken) }

    /// A file of another app. The access to it begins now and ends with this value.
    public static func document(at url: URL) -> PickedFile {
        let file = ForeignFile(url)
        return PickedFile(isPhoto: false) { target in
            try await file.copy(to: target)
            return Label(name: url.lastPathComponent, mimeType: FileName.mimeType(of: url))
        }
    }

    /// A photo of the library. `fetch` gets it when its turn comes: it puts a copy into a temporary file of the app and
    /// tells the name that the photo has in the library.
    public static func photo(_ fetch: @escaping @Sendable () async throws -> (file: URL, name: String)) -> PickedFile {
        PickedFile(isPhoto: true) { target in
            let (file, name) = try await fetch()
            defer { try? FileManager.default.removeItem(at: file) }
            try FileManager.default.moveItem(at: file, to: target)
            let named = URL(filePath: name)
            // The library makes one up for a photo without a name.
            let isMadeUp = UUID(uuidString: named.deletingPathExtension().lastPathComponent) != nil
            return Label(name: isMadeUp ? "" : name, mimeType: FileName.mimeType(of: named))
        }
    }

    /// Copies the file to `target`. There is nothing at this address after a failure. The caller calls `taken` when the
    /// copy is safe.
    public func stage(at target: URL, _ names: FileName.Defaults) async throws -> StagedFile {
        do {
            var label = try await copy(target)
            guard try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 > 0 else {
                throw Failure.invalidFields
            }
            if try await UploadPicture.convert(target) { label = label.ofJPEG }
            // The original can have a rule under which a locked device could not read the copy.
            #if os(iOS)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: target.path(percentEncoded: false)
            )
            #endif
            let title = FileName.staged(
                label.name, isPhoto: isPhoto, photo: names.photo(label.mimeType), document: names.document
            )
            return StagedFile(target, title: title, mimeType: label.mimeType, isDocument: isDocument)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw Self.failure(error)
        }
    }

    /// A file that is still in iCloud needs the network. Everything else is about reading and writing files.
    public static func failure(_ error: any Error) -> any Error {
        if error is CancellationError || error is Failure { return error }
        let error = error as NSError
        let chain = sequence(state: [error]) { (rest: inout [NSError]) -> NSError? in
            guard let next = rest.popLast() else { return nil }
            rest += next.underlyingErrors.map { $0 as NSError }
            return next
        }
        let needsNetwork = chain.contains { error in
            switch error.domain {
            case NSURLErrorDomain: true
            case NSCocoaErrorDomain:
                [NSUbiquitousFileUnavailableError, NSUbiquitousFileUbiquityServerNotAvailable].contains(error.code)
            default: false
            }
        }
        return needsNetwork ? Failure.network : Failure.storage
    }
}

/// A file that another app or iCloud lets this app read.
private final class ForeignFile: Sendable {
    private let url: URL
    private let isScoped: Bool

    init(_ url: URL) {
        self.url = url
        isScoped = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if isScoped { url.stopAccessingSecurityScopedResource() }
    }

    /// The coordinator downloads the file first when it is only in iCloud. It holds up its thread until then, so that
    /// is none of the few that all tasks share.
    func copy(to target: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                var refusal: NSError?
                var result: Result<Void, any Error>?
                NSFileCoordinator().coordinate(readingItemAt: url, error: &refusal) { url in
                    result = Result { try Self.copy(url.resolvingSymlinksInPath(), to: target) }
                }
                continuation.resume(with: result ?? .failure(refusal ?? Failure.storage))
            }
        }
    }

    private static func copy(_ source: URL, to target: URL) throws {
        // A folder can look like a file, such as a document of Pages.
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.storage
        }
        try FileManager.default.copyItem(at: source, to: target)
    }
}
