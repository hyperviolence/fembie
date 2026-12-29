import Foundation

nonisolated enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case levels
    case stash
    case wellbeing
    case labs
    case regimen
    case settings

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .levels: "Levels"
        case .stash: "Stash"
        case .wellbeing: "Wellbeing"
        case .labs: "Labs"
        case .regimen: "Regimen"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .levels: "chart.xyaxis.line"
        case .stash: "pills"
        case .wellbeing: "heart"
        case .labs: "testtube.2"
        case .regimen: "calendar"
        case .settings: "gearshape"
        }
    }

    static func notificationDestination(for identifier: String) -> AppTab? {
        if identifier.hasPrefix(StashWarning.identifierPrefix) { return .stash }
        if identifier.hasPrefix(LevelNotificationEvent.identifierPrefix) {
            return .levels
        }
        if identifier == CheckInReminderScheduler.identifier {
            return .wellbeing
        }
        if identifier.hasPrefix(RegimenNotificationEvent.identifierPrefix) {
            return .regimen
        }
        return nil
    }
}
