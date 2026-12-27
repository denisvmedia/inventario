import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// What the uploads do to the screens around them. Only a window runs the tasks of a view and opens an alert.
@MainActor
@Suite(.timeLimit(.minutes(5)))
struct UploadViewTests {
    /// Waits for something that a view does, and fails when it does not.
    private func see(_ comment: Comment, until isMet: () -> Bool) async throws {
        for _ in 0..<150 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(isMet(), comment)
    }

    // MARK: - An open inventory

    private struct Screen: View {
        let sample: SampleUploads
        let banners: Banners
        let showsRow: Bool

        var body: some View {
            VStack {
                if showsRow { UploadsRow(sample.uploads.files(for: sample.target)) }
            }
            .modifier(UploadNews(uploads: sample.uploads, workspace: sample.workspace))
            .task { await sample.uploads.run() }
            .environment(sample.uploads)
            .environment(banners)
        }
    }

    @Test
    func theScreensLoadAgainAfterTheLastFile() async throws {
        let sample = try await SampleUploads()
        let window = try HostedWindow(Screen(sample: sample, banners: Banners(), showsRow: false))
        defer { window.close() }
        await sample.send()
        try await see("The first file changes nothing") { sample.workspace.version == 1 }

        await sample.send()
        try await see("The second file changes nothing") { sample.workspace.version == 2 }
    }

    @Test(arguments: [false, true])
    func aBannerTellsAboutAStuckFileThatIsOutOfSight(isInSight: Bool) async throws {
        // The queue can try the first file again at any time, so every try has the same end.
        let sample = try await SampleUploads(.network, .network, .network, .network, .network, .network)
        let banners = Banners()
        let window = try HostedWindow(Screen(sample: sample, banners: banners, showsRow: isInSight))
        defer { window.close() }

        await sample.send()
        if isInSight {
            try await see("The file is not in sight") { sample.uploads.isInSight(sample.target) }
            try await Task.sleep(for: .milliseconds(500))
            #expect(banners.current == nil)
        }
        // The row tells only about its own item.
        await sample.send(to: sample.workspace.target("2"))
        if !isInSight { try await see("There is no banner") { banners.current?.text == .Uploads.uploadOffline } }
    }

    // MARK: - The question before another account

    @MainActor
    @Observable
    final class Stage {
        var isCovered = false
        var showsSheet = false
    }

    private struct SignIn: View {
        @Bindable var stage: Stage
        let asker: OtherAccount

        var body: some View {
            Color.clear
                .sheet(isPresented: $stage.showsSheet) { Text(verbatim: "Sheet") }
                .modifier(OtherAccountQuestion(asker: asker))
                .environment(\.isCovered, stage.isCovered)
        }
    }

    /// The person can have opened a form or the screen for the server while the sign-in was on its way.
    @Test(arguments: [false, true])
    func theQuestionComesWhenNothingCoversTheSignIn(isSheet: Bool) async throws {
        let sample = try await SampleUploads(.network)
        await sample.send()
        let (stage, asker) = (Stage(), OtherAccount())
        let window = try HostedWindow(SignIn(stage: stage, asker: asker))
        defer { window.close() }
        var alert: UIAlertController? {
            sequence(first: window.window.rootViewController) { $0?.presentedViewController }
                .compactMap { $0 as? UIAlertController }.first
        }
        if isSheet { stage.showsSheet = true } else { stage.isCovered = true }
        try await Task.sleep(for: .seconds(1))

        let answer = Task { await asker.admits(DataOwner(scope: "scope", account: "other"), sample.uploads) }
        try await see("Nobody is asked") { asker.question != nil }
        try await Task.sleep(for: .seconds(1))
        if !isSheet { #expect(alert == nil) }
        (stage.showsSheet, stage.isCovered) = (false, false)

        try await see("The question does not appear") { alert != nil }
        #expect(alert?.message?.contains("1") == true)
        #expect(alert?.actions.count == 2)
        answer.cancel()
        try await see("The question stays") { alert == nil }
    }
}
