import Accessibility
import InventarioCore
import SwiftUI

extension Failure {
    /// What a person reads about it.
    public var text: LocalizedStringResource {
        LocalizedStringResource(String.LocalizationValue(textKey), table: "Common", bundle: .module)
    }
}

extension LocalizedStringResource {
    /// Lets VoiceOver read it now. Otherwise the name of the control that has the focus would interrupt it.
    public func announce() {
        var announcement = AttributedString(String(localized: self))
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

/// Why something did not work.
public struct ErrorText: View {
    private let text: LocalizedStringResource

    public init(_ text: LocalizedStringResource) {
        self.text = text
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
            Text(text)
        }
        .font(.note)
        .foregroundStyle(.brandDanger)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("error")
    }
}

/// The error of an `ActionForm`, as the row below the field that it is about.
public struct ErrorRow<Remedy: View>: View {
    @Environment(\.errorPlace) private var place
    private let text: LocalizedStringResource
    private let remedy: Remedy

    /// `remedy` is what helps against the error, if there is something to show.
    public init(_ text: LocalizedStringResource, @ViewBuilder remedy: () -> Remedy = EmptyView.init) {
        self.text = text
        self.remedy = remedy()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ErrorText(text)
            remedy
        }
        // With the remedy, so the form keeps that above its button, too.
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { place?.frames[name] = $0 })
        .onDisappear { place?.frames[name] = nil }
        .listRowBackground(Color.brandSurface)
        .listRowSeparator(.hidden, edges: .top)
        .listRowInsets(.top, 0)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .id(ErrorRow<EmptyView>.id(name))
    }

    private var name: String { String(localized: text) }
}

extension ErrorRow where Remedy == EmptyView {
    /// The id of the row in an `ActionForm`, with a remedy or without. A form can have an error at more than one field.
    static func id(_ text: String) -> String { "error: \(text)" }
}

/// Stands in for something that could not be loaded, and loads it again.
public struct FailureRow: View {
    private let text: LocalizedStringResource
    private let retry: () -> Void

    public init(_ failure: Failure, retry: @escaping () -> Void) {
        self.init(failure.text, retry: retry)
    }

    public init(_ text: LocalizedStringResource, retry: @escaping () -> Void) {
        self.text = text
        self.retry = retry
    }

    public var body: some View {
        VStack(spacing: 12) {
            ErrorText(text)
            Button(.Common.retry, action: retry)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("retry")
        }
        .frame(maxWidth: .infinity)
        .padding()
        .onAppear(perform: text.announce)
    }
}
