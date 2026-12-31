import Foundation
import Testing
@testable import fembie

struct LocalizationPreparationTests {
    @Test func displayLabelsAreAvailable() {
        #expect(!InjectionSide.left.label.isEmpty)
        #expect(!InjectionSide.right.label.isEmpty)
        #expect(!RegimenSubstance.estradiol.displayName.isEmpty)
        #expect(!RegimenSubstance.progesterone.displayName.isEmpty)
        #expect(!LevelNotificationKind.e2Peak.label.isEmpty)
    }

    @Test func localizedLabelsDoNotChangeStoredIdentifiers() throws {
        let encoder = JSONEncoder()
        #expect(String(bytes: try encoder.encode(InjectionSide.left), encoding: .utf8) == "\"left\"")
        let substance = try encoder.encode(RegimenSubstance.progesterone)
        #expect(String(bytes: substance, encoding: .utf8) == "\"progesterone\"")
        #expect(String(bytes: try encoder.encode(LevelNotificationKind.e2Peak), encoding: .utf8) == "\"e2Peak\"")
    }

    @Test(arguments: [("de", "Links"), ("ru", "Левая"), ("sv", "Vänster")])
    func compiledCatalogContainsTranslations(language: String, expected: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let localizedBundle = try #require(Bundle(path: path))
        #expect(localizedBundle.localizedString(forKey: "Left", value: nil, table: nil) == expected)
    }

    @Test func activeLanguageLocalizesDynamicDisplayLabels() {
        let expected = ["de": "Links", "ru": "Левая", "sv": "Vänster"]
        let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) }
        if let language, let label = expected[language] {
            #expect(InjectionSide.left.label == label)
        }
    }
}
