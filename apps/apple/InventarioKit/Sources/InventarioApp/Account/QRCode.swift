import CoreImage.CIFilterBuiltins
import SwiftUI

/// A text as a picture that another device reads. It is black on white also in the dark.
struct QRCode: View {
    @ScaledMetric private var side: CGFloat = 200
    @State private var picture: CGImage?
    let text: String

    var body: some View {
        ZStack {
            if let picture {
                Image(decorative: picture, scale: 1).interpolation(.none).resizable().scaledToFit()
            }
        }
        .frame(maxWidth: min(side, 280))
        .aspectRatio(1, contentMode: .fit)
        .padding(12)
        .background(.white, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(.Account.authenticatorQr))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("authenticator-qr")
        .onChange(of: text, initial: true) { picture = Self.draw(text) }
    }

    /// One pixel for each cell. Nil for a text that is too long for a code.
    nonisolated static func draw(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
