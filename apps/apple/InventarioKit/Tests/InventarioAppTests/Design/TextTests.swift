import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

struct TextTests {
    private func text(_ resource: LocalizedStringResource, in language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    @Test(arguments: Failure.allCases)
    func everyFailureHasATextInEachLanguage(failure: Failure) {
        let texts = ["en", "cs", "ru"].map { text(failure.text, in: $0) }
        #expect(!texts.contains(failure.textKey))
        #expect(Set(texts).count == 3)
    }

    @Test
    func theVersionIsInTheText() {
        #expect(text(.About.appVersion("1.2.3"), in: "en") == "Version 1.2.3")
    }
}
