import InventarioCore
import SwiftUI

/// The version of the app and the texts that come with it.
public struct AboutView: View {
    private let app: AppInfo

    public init(app: AppInfo = .current) {
        self.app = app
    }

    public var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: app.name).font(.headline)
                    Text(.About.appVersion(app.version)).foregroundStyle(.brandMuted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("version")
            }
            .listRowBackground(Color.brandSurface)
            Section {
                ForEach(LegalText.allCases, id: \.self) { text in
                    NavigationLink {
                        LegalTextView(text)
                    } label: {
                        Text(text.title)
                    }
                    .accessibilityIdentifier(text.rawValue)
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .readableRows()
        .scrollContentBackground(.hidden)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
        .navigationTitle(Text(.About.aboutAndLicenses))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A file of the app that states terms. The raw value is its name.
enum LegalText: String, CaseIterable {
    case license = "LICENSE"
    case notices = "THIRD_PARTY_NOTICES"

    var title: LocalizedStringResource {
        switch self {
        case .license: .About.polyformLicense
        case .notices: .About.thirdPartyNotices
        }
    }

    /// Nil when the app was built without the file.
    func read(from bundle: Bundle = .main) -> String? {
        guard let file = bundle.url(forResource: rawValue, withExtension: nil) else { return nil }
        // parity-ops: none, the file is in the app
        return try? String(contentsOf: file, encoding: .utf8)
    }
}

private struct LegalTextView: View {
    private let text: LegalText

    init(_ text: LegalText) {
        self.text = text
    }

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding()
        }
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
        .navigationTitle(Text(text.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var content: some View {
        if let content = text.read() {
            Text(verbatim: content)
                .textSelection(.enabled)
                .accessibilityIdentifier("legal-text")
        } else {
            ErrorText(.About.licenseTextUnavailable)
        }
    }
}
