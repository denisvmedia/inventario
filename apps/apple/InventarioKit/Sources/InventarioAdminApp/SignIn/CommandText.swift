import InventarioApp
import SwiftUI

/// A command for the server, to read and to copy.
struct CommandText: View {
    private let command: String

    init(_ command: String) {
        self.command = command
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                // A row of a form would cut a selectable text after its first line.
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.brandBackground, in: .rect(cornerRadius: 12))
            CopyButton(command).buttonStyle(.bordered)
        }
        // Larger letters would break the words of the command.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
