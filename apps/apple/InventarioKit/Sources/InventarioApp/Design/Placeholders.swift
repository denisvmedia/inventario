import SwiftUI

/// Something is under way, and there is nothing to show yet.
public struct ProgressLine: View {
    public init() {}

    public var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .padding()
    }
}

/// Stands in for a list that has nothing in it.
public struct EmptyState: View {
    private let title: Text
    private let symbol: String
    private let explanation: Text?

    public init(_ title: Text, symbol: String, explanation: Text? = nil) {
        self.title = title
        self.symbol = symbol
        self.explanation = explanation
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                title.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: symbol).foregroundStyle(.tint)
            }
        } description: {
            explanation.foregroundStyle(.brandMuted)
        }
    }
}
