import Foundation
import Observation
import UserNotifications

nonisolated enum AppTab: Hashable, Sendable {
    case stash
    case levels
    case wellbeing
    case labs
    case regimen
    case settings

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

@MainActor
@Observable
final class NotificationNavigationModel {
    var selectedTab: AppTab = .levels

    func openNotification(identifier: String) {
        guard let destination = AppTab.notificationDestination(for: identifier) else { return }
        selectedTab = destination
    }
}

@MainActor
final class NotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate {
    private let navigation: NotificationNavigationModel

    init(
        navigation: NotificationNavigationModel,
        center: UNUserNotificationCenter = .current()
    ) {
        self.navigation = navigation
        super.init()
        center.delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        handleNotificationResponse(
            actionIdentifier: response.actionIdentifier,
            notificationIdentifier: response.notification.request.identifier,
            completionHandler: completionHandler
        )
    }

    nonisolated func handleNotificationResponse(
        actionIdentifier: String,
        notificationIdentifier: String,
        completionHandler: @escaping @Sendable () -> Void
    ) {
        guard actionIdentifier == UNNotificationDefaultActionIdentifier else {
            completionHandler()
            return
        }

        Task { @MainActor [navigation] in
            navigation.openNotification(identifier: notificationIdentifier)
            completionHandler()
        }
    }
}
