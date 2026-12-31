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
}
