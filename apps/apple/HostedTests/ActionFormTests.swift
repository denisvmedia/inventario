import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because a form scrolls only in a window.
@MainActor
struct ActionFormTests {
    /// What the form shows, and where its rows and its button are in the window.
    @Observable
    final class Page {
        var error: LocalizedStringResource?
        /// Another error, at the last field.
        var lastError: LocalizedStringResource?
        var focus: Int? = 1
        /// Whether there is one more row above the others.
        var hasRowAbove = false
        var frames: [String: CGRect] = [:]
        /// The part of the window at the top that belongs to the system.
        var top = CGFloat.zero

        func isInSight(_ row: String) -> Bool {
            guard let frame = frames[row], let button = frames["button"] else { return false }
            return frame.minY >= top && frame.maxY <= button.minY
        }
    }

    private struct Sample: View {
        let page: Page

        var body: some View {
            ActionForm(error: page.lastError ?? page.error, focus: page.focus) {
                if page.hasRowAbove { Section { row(0) } }
                Section {
                    row(1)
                    if let error = page.error { errorRow(error, "error") }
                    row(2)
                    row(3)
                    if let error = page.lastError { errorRow(error, "last error") }
                }
            } action: {
                MainButton("Go", isBusy: false) {}.onFrame { page.frames["button"] = $0 }
            }
            // The sizes above are for this text size, and a simulator can have another one.
            .dynamicTypeSize(.large)
        }

        /// The id goes around the frame. The form does not find a row by an id further in.
        private func errorRow(_ error: LocalizedStringResource, _ name: String) -> some View {
            ErrorRow(error).onFrame { page.frames[name] = $0 }.id(ErrorRow.id(String(localized: error)))
        }

        private func row(_ id: Int) -> some View {
            Color.clear.frame(height: 110).onFrame { page.frames["\(id)"] = $0 }.id(id)
        }
    }

    private let page = Page()
    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Sample(page: page))
        window.isHidden = false
        window.layoutIfNeeded()
        page.top = window.safeAreaInsets.top
        // Away from the edges of the screen. A field fits above the button, but not together with an error. The system
        // takes more of the window on an iPhone than on an iPad.
        window.frame = CGRect(x: 0, y: 150, width: 360, height: page.top + 200)
    }

    /// Waits until the form has come to rest.
    private func rest() async throws { try await Task.sleep(for: .seconds(1.5)) }

    /// Whether a row comes into sight and is still there when the form has come to rest. A slow simulator takes long.
    private func staysInSight(_ row: String) async throws -> Bool {
        for _ in 0..<100 where !page.isInSight(row) { try await Task.sleep(for: .milliseconds(100)) }
        try await rest()
        return page.isInSight(row)
    }

    @Test
    func anErrorStaysInSight() async throws {
        defer { window.isHidden = true }
        #expect(try await staysInSight("1"))

        page.error = "Something is wrong with the first field"
        #expect(try await staysInSight("error"))

        for _ in 0..<3 {
            window.frame.size.height -= 1
            #expect(try await staysInSight("error"))
        }
    }

    @Test
    func theErrorOfTheFormIsInSightAlsoWhenThereIsOneAbove() async throws {
        defer { window.isHidden = true }
        page.error = "Something is wrong with the first field"
        page.focus = 3
        try await rest()

        page.lastError = "Something is wrong with the last field"
        #expect(try await staysInSight("last error"))
    }

    @Test
    func aLongErrorShowsItsFirstLine() async throws {
        defer { window.isHidden = true }
        page.error = "\(String(repeating: "Something is wrong with the first field. ", count: 20))"
        try await rest()

        let error = try #require(page.frames["error"])
        let button = try #require(page.frames["button"])
        #expect(error.maxY > button.minY)
        #expect((page.top...button.minY - 40).contains(error.minY))
    }

    /// iOS 26 ends the app when a list scrolls to a row that it does not have. The pauses go from the same frame up to
    /// the scrolls that follow later.
    @Test
    func anErrorCanComeAndGoAtAnyMoment() async throws {
        defer { window.isHidden = true }
        page.focus = nil
        try await rest()
        for step in 0..<300 {
            page.lastError = step.isMultiple(of: 2) ? (step.isMultiple(of: 4) ? "Too short" : "Too long") : nil
            try await Task.sleep(for: .milliseconds([0, 1, 8, 17, 40, 90, 398, 400, 402, 410][step % 10]))
        }
        page.lastError = "Too short"
        #expect(try await staysInSight("last error"))
    }

    @Test
    func theFieldStaysInSightWhenARowComesAboveIt() async throws {
        defer { window.isHidden = true }
        try await rest()

        page.hasRowAbove = true
        // Until the new row is there, the field is still in its old place.
        for _ in 0..<100 where page.frames["0"] == nil { try await Task.sleep(for: .milliseconds(100)) }
        try #require(page.frames["0"] != nil)
        #expect(try await staysInSight("1"))
    }

    @Test
    func theNextFieldIsInSightAlsoWhenAnErrorIsLeft() async throws {
        defer { window.isHidden = true }
        page.error = "Something is wrong with the first field"
        try #require(try await staysInSight("error"))

        page.focus = 3
        #expect(try await staysInSight("3"))

        window.frame.size.height -= 1
        #expect(try await staysInSight("3"))
    }
}

extension View {
    fileprivate func onFrame(_ action: @escaping (CGRect) -> Void) -> some View {
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: action)
    }
}
