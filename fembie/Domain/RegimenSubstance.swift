import Foundation

/// Stable treatment identity; missing values in old files mean estradiol.
nonisolated enum RegimenSubstance: String, Codable, CaseIterable, Identifiable, Sendable {
    case estradiol
    case progesterone

    var id: Self { self }
    var displayName: String {
        switch self {
        case .estradiol: "Estradiol"
        case .progesterone: "Progesterone"
        }
    }

    static let progesteroneFormulation = "Micronized progesterone (oral capsule)"
}
