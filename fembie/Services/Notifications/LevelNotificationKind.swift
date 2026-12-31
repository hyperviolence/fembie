import Foundation
import EstradiolPK

nonisolated enum LevelNotificationKind: String, CaseIterable, Codable, Sendable {
    case e2Peak, e2Low, rateHighest, rateLowest

    var label: String {
        switch self {
        case .e2Peak: String(localized: "E2 is at its peak")
        case .e2Low: String(localized: "E2 is at its low")
        case .rateHighest: String(localized: "The rate-of-change is the highest")
        case .rateLowest: String(localized: "The rate-of-change is the lowest")
        }
    }

    var notificationBody: String {
        switch self {
        case .e2Peak: String(localized: "E2 levels are currently at their highest. Open fembie to view your graph.")
        case .e2Low: String(localized: "E2 levels are currently at their lowest. Open fembie to view your graph.")
        case .rateHighest: String(localized: "E2 rate-of-change is at its highest now. Open fembie to view your graph.")
        case .rateLowest: String(localized: "E2 rate-of-change is at its lowest now. Open fembie to view your graph.")
        }
    }

    var value: KeyPath<PredictionPoint, Double> {
        switch self {
        case .e2Peak, .e2Low: \.estradiolPicogramsPerMilliliter
        case .rateHighest, .rateLowest: \.rateOfChangePicogramsPerMilliliterPerHour
        }
    }

    var isMaximum: Bool { self == .e2Peak || self == .rateHighest }
}
