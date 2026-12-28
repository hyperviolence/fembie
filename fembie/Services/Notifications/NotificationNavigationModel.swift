import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class NotificationNavigationModel {
    private let defaults: UserDefaults
    private static let hiddenTabsKey = "hiddenTabs"
    private(set) var hiddenTabs: Set<AppTab>
    var selectedTab: AppTab
    var presentedTab: AppTab?
    var isCustomizingTabs = false
    private var pendingDestination: AppTab?

    var visibleTabs: [AppTab] {
        AppTab.allCases.filter { !hiddenTabs.contains($0) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Self.hiddenTabsKey) ?? []
        let hidden = Set(stored.compactMap(AppTab.init(rawValue:))).subtracting([.settings])
        hiddenTabs = hidden
        selectedTab = AppTab.allCases.first { !hidden.contains($0) } ?? .settings
    }

    func setVisible(_ visible: Bool, for tab: AppTab) {
        guard tab != .settings else { return }
        if visible {
            hiddenTabs.remove(tab)
            if presentedTab == tab { presentedTab = nil }
        } else {
            if selectedTab == tab { selectedTab = .settings }
            hiddenTabs.insert(tab)
        }
        defaults.set(hiddenTabs.map(\.rawValue).sorted(), forKey: Self.hiddenTabsKey)
    }

    func finishCustomization() {
        let destination = pendingDestination ?? .settings
        pendingDestination = nil
        open(destination)
    }

    func open(_ tab: AppTab) {
        if isCustomizingTabs {
            pendingDestination = tab
            isCustomizingTabs = false
            return
        }
        if hiddenTabs.contains(tab) {
            presentedTab = tab
        } else {
            presentedTab = nil
            selectedTab = tab
        }
    }

    func openNotification(identifier: String) {
        guard let destination = AppTab.notificationDestination(for: identifier) else { return }
        open(destination)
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
