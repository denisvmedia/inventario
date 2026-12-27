import InventarioApp
import InventarioCore
import SwiftUI

/// The role of an operator and the facts about the sign-in, as rows of a list. When the role is not known or the facts
/// could not be loaded, they say so and offer to ask again.
struct OperatorFacts: View {
    private let model: OperatorModel

    init(_ model: OperatorModel) {
        self.model = model
    }

    var body: some View {
        if let role = model.role {
            Fact(.Shared.role) { Text(role.title) }
                .accessibilityIdentifier("role")
        }
        switch model.stage {
        case .loading:
            Fact(model.role == nil ? .Shared.role : .Shared.twoStep) { ProgressView() }
        case .failed(let failure):
            FailureRow(failure, retry: retry)
        case .loaded(let profile):
            if model.role == nil { FailureRow(.Office.roleUnknown, retry: retry) }
            Fact(.Shared.twoStep) { Text(profile.needsSecondStep ? .Office.twoStepRequired : .Office.twoStepOptional) }
                .accessibilityIdentifier("two-step")
            if let lastSignIn = profile.lastSignIn {
                Fact(.Office.lastSignIn) { Text(lastSignIn, format: .dateTime.day().month().year().hour().minute()) }
                    .accessibilityIdentifier("last-sign-in")
            }
        }
    }

    private func retry() {
        Task { await model.load() }
    }
}

extension OperatorRole {
    var title: LocalizedStringResource {
        switch self {
        case .platformAdmin: .Office.platformAdmin
        case .supportAgent: .Office.supportAgent
        }
    }
}

/// A name and what it stands for.
private struct Fact<Value: View>: View {
    private let name: LocalizedStringResource
    private let value: Value

    init(_ name: LocalizedStringResource, @ViewBuilder value: () -> Value) {
        self.name = name
        self.value = value()
    }

    var body: some View {
        LabeledContent {
            value.foregroundStyle(Color.primary)
        } label: {
            Text(name).foregroundStyle(.brandMuted)
        }
        .accessibilityElement(children: .combine)
    }
}
