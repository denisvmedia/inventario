import InventarioCore
import SwiftUI

/// A form for an item: its bar, the question before something gets lost, and what follows when it is done.
struct FormPage: View {
    @Environment(\.open) private var open
    @Environment(\.close) private var close
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Banners.self) private var banners: Banners?
    @State private var made = Once<FormModel>()
    @State private var asksToDiscard = false
    let title: LocalizedStringResource
    let makeModel: () -> FormModel

    init(title: LocalizedStringResource, makeModel: @escaping () -> FormModel) {
        self.title = title
        self.makeModel = makeModel
    }

    var body: some View {
        let model = made.value(makeModel)
        content(of: model)
            .pageBackground()
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { leave(model) }
                        .keyboardShortcut(model.focus == nil ? .cancelAction : nil)
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("close")
                        .confirmationDialog(
                            Text(.Form.discardTitle), isPresented: $asksToDiscard, titleVisibility: .visible
                        ) {
                            Button(.Form.discard, role: .destructive) { discard(model) }
                                .accessibilityIdentifier("discard")
                            // The system hides a button with the role to cancel here.
                            Button(.Form.keepEditing) {}
                        } message: {
                            Text(.Form.discardIntro)
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    MainButton(model.triesAgain ? .Common.retry : .Common.save, isBusy: model.isBusy) { model.save() }
                        .environment(\.isInBar, true)
                        .disabled(model.form == nil)
                }
            }
            .interactiveDismissDisabled(model.isBusy || model.asksBeforeLeaving)
            // The usual sheet of an iPad shows a third of the form.
            .presentationSizing(.page)
            .task { await model.run() }
            .onChange(of: scenePhase) { if scenePhase == .active { model.returned() } }
            .task {
                for await end in Observations({ model.end }) {
                    if let end { return show(end, model) }
                }
            }
            // A swipe closes a form without changes. Then nothing of it is needed any more.
            .onDisappear { if close.isDone, model.end == nil { model.discard() } }
    }

    @ViewBuilder private func content(of model: FormModel) -> some View {
        if model.form != nil {
            FormContent(model: model)
        } else {
            ZStack {
                Color.clear
                if model.loadFailure == .missing {
                    GonePage()
                } else if let failure = model.loadFailure {
                    FailureRow(failure) { Task { await model.load() } }
                } else {
                    ProgressLine()
                }
            }
        }
    }

    private func leave(_ model: FormModel) {
        if model.asksBeforeLeaving { asksToDiscard = true } else { discard(model) }
    }

    private func discard(_ model: FormModel) {
        model.discard()
        close()
    }

    private func show(_ end: FormModel.End, _ model: FormModel) {
        switch end {
        case .item(let id):
            // The page of an item that was opened for a change is below the form.
            if case .item = model.subject { close() } else { open(.item(id: id)) }
            banners?.show(.Form.saved)
        case .draft:
            close(for: .inbox)
            banners?.show(.Form.draftSaved)
        case .review:
            close(for: .inbox)
        }
        model.workspace.reload()
    }
}
