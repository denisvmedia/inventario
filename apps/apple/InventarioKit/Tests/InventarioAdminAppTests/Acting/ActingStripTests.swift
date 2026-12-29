import SwiftUI
import Testing

@testable import InventarioAdminApp

struct ActingStripTests {
    @Test(arguments: ["en", "cs", "ru"])
    func aNarrowStripHasRoomForTheNameAboveTheEndButton(language: String) throws {
        let name = "Alexandra Maria Rutherford-Langford"
        let strip = ActingStrip(name: name, countdown: "29:59") {}
        let title = Text(.Acting.actingAs(name)).font(.subheadline.weight(.semibold))
        let end = Button(.Acting.actingEnd) {}.buttonStyle(.borderedProminent).fixedSize()

        // Compare with the full localized text at the strip's font limit. An accessibility label
        // alone still contains the entire name when the displayed text ends in an ellipsis.
        let locale = Locale(identifier: language)
        let identity = try size(title.frame(width: 260), locale: locale, type: .accessibility1)
        let button = try size(end, locale: locale, type: .accessibility1)
        let narrow = try size(strip.frame(width: 320), locale: locale, type: .accessibility5)
        #expect(narrow.height >= identity.height + button.height)
        let wide = try size(strip.frame(width: 1024), locale: locale, type: .accessibility5)
        #expect(wide.height < narrow.height)
    }

    private func size(_ view: some View, locale: Locale, type: DynamicTypeSize) throws -> CGSize {
        let localized = view.environment(\.locale, locale).environment(\.dynamicTypeSize, type)
        var measured: CGSize?
        ImageRenderer(content: localized).render { size, _ in measured = size }
        return try #require(measured)
    }
}
