import InventarioCore
import SwiftUI

/// The texts about the server that differ between the two apps.
public struct ServerTexts {
    let title: LocalizedStringResource
    let intro: LocalizedStringResource
    let warning: LocalizedStringResource

    /// `warning` says what a change of the server ends and deletes.
    public init(title: LocalizedStringResource, intro: LocalizedStringResource, warning: LocalizedStringResource) {
        self.title = title
        self.intro = intro
        self.warning = warning
    }

    static let inventory = ServerTexts(
        title: .Start.connectTitle, intro: .Start.connectIntro, warning: .Start.switchWarning
    )
}

/// Asks for the address of a server. It is the first screen of the app, and it covers everything else when the person
/// changes the server.
struct ServerScreen: View {
    private enum Field {
        case address
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @FocusState private var focus: Field?
    @State private var model: ServerModel
    @State private var showsAbout = false
    /// Counts the times that Return has sent nothing.
    @State private var refusals = 0
    private let texts: ServerTexts
    private let hasArtwork: Bool
    private let close: () -> Void

    init(_ model: ServerModel, texts: ServerTexts, hasArtwork: Bool, close: @escaping () -> Void = {}) {
        _model = State(initialValue: model)
        self.texts = texts
        self.hasArtwork = hasArtwork
        self.close = close
    }

    var body: some View {
        NavigationStack {
            StartPage(hasArtwork: hasArtwork) {
                ActionForm(error: model.failure?.text, focus: focus) {
                    // The keyboard takes the room of the artwork.
                    PageHeader(texts.title, text: texts.intro, hasArtwork: hasArtwork && focus == nil)
                    Section { address }
                } action: {
                    MainButton(.Start.connect, isBusy: model.isBusy, action: connect)
                        .disabled(!model.canConnect && !model.isBusy)
                }
            }
            .animation(.default, value: focus)
            .toolbar {
                if model.current != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Common.cancel, role: .cancel, action: cancel)
                            .disabled(model.phase == .switching)
                            .accessibilityIdentifier("cancel")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(.About.aboutAndLicenses, systemImage: "info.circle") { showsAbout = true }
                        .accessibilityIdentifier("about")
                }
            }
            .navigationDestination(isPresented: $showsAbout) { AboutView() }
        }
        .alert(Text(.Start.changeServer), isPresented: isConfirming) {
            Button(.Common.cancel, role: .cancel, action: model.cancel)
            Button(.Start.changeServer, role: .destructive, action: model.confirm)
        } message: {
            Text(texts.warning)
        }
        .onChange(of: scenePhase, initial: true) { model.presence.isActive = scenePhase == .active }
        .task(id: model.failure) { await model.waitForPermission() }
        .onChange(of: model.phase) {
            if model.phase == .done { close() }
        }
        .onChange(of: model.failure) {
            if model.failure != nil, model.failure != .localNetworkDenied { focus = .address }
        }
        .onChange(of: refusals) { focus = .address }
        .onAppear {
            // At the first start the keyboard would hide what the app is about.
            if model.current != nil { focus = .address }
        }
    }

    @ViewBuilder private var address: some View {
        FieldRow(
            .Start.serverAddress, text: $model.address,
            prompt: typeSize.isAccessibilitySize ? "example.org" : "inventory.example.org", focus: $focus, .address
        )
        .keyboardType(.URL)
        .textContentType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.go)
        .onSubmit(submit)
        .accessibilityIdentifier("address")
        if let failure = model.failure { ErrorRow(failure.text) }
        if model.failure == .localNetworkDenied {
            Button(.Common.lockOpenSettings) {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("open-settings")
        }
    }

    /// The buttons of the alert decide, not its disappearance.
    private var isConfirming: Binding<Bool> {
        Binding {
            if case .confirming = model.phase { true } else { false }
        } set: { _ in }
    }

    private func connect() {
        model.connect()
    }

    /// Return takes the focus away, also when nothing was sent because the address is still wrong.
    private func submit() {
        let failure = model.failure
        connect()
        guard !model.isBusy else { return }
        refusals += 1
        if model.failure == failure { failure?.text.announce() }
    }

    private func cancel() {
        model.cancel()
        close()
    }
}
