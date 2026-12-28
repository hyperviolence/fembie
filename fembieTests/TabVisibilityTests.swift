import Foundation
import Testing
@testable import fembie

@MainActor
struct TabVisibilityTests {
    private func withDefaults(_ test: (UserDefaults) -> Void) throws {
        let suite = "TabVisibilityTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        test(defaults)
    }

    @Test func visibilityPersistsAndRestoresOriginalOrder() throws {
        try withDefaults { defaults in
            let model = NotificationNavigationModel(defaults: defaults)
            #expect(model.visibleTabs == [.levels, .stash, .wellbeing, .labs, .regimen, .settings])
            #expect(model.selectedTab == .levels)
            model.setVisible(false, for: .levels)
            model.setVisible(false, for: .labs)
            #expect(model.selectedTab == .settings)

            let restored = NotificationNavigationModel(defaults: defaults)
            #expect(restored.visibleTabs == [.stash, .wellbeing, .regimen, .settings])
            #expect(restored.selectedTab == .stash)
            restored.setVisible(true, for: .levels)
            #expect(NotificationNavigationModel(defaults: defaults).visibleTabs ==
                [.levels, .stash, .wellbeing, .regimen, .settings])
        }
    }

    @Test func customizationRestoresSettingsAfterTabBarRebuild() throws {
        try withDefaults { defaults in
            let model = NotificationNavigationModel(defaults: defaults)
            model.selectedTab = .settings
            model.isCustomizingTabs = true
            model.setVisible(false, for: .stash)
            model.selectedTab = .levels
            model.setVisible(false, for: .labs)
            model.isCustomizingTabs = false
            model.finishCustomization()
            #expect(model.selectedTab == .settings)
            #expect(model.hiddenTabs == [.labs, .stash])
        }
    }

    @Test func notificationDuringCustomizationOpensAfterDismissal() throws {
        try withDefaults { defaults in
            let model = NotificationNavigationModel(defaults: defaults)
            model.isCustomizingTabs = true
            model.setVisible(false, for: .wellbeing)
            model.openNotification(identifier: CheckInReminderScheduler.identifier)
            #expect(!model.isCustomizingTabs)
            #expect(model.presentedTab == nil)
            model.finishCustomization()
            #expect(model.presentedTab == .wellbeing)
            #expect(model.hiddenTabs == [.wellbeing])
        }
    }

    @Test func settingsAlwaysRemainsReachable() throws {
        try withDefaults { defaults in
            defaults.set(["settings", "removedTab"], forKey: "hiddenTabs")
            let model = NotificationNavigationModel(defaults: defaults)
            #expect(model.hiddenTabs.isEmpty)
            for tab in AppTab.allCases {
                model.setVisible(false, for: tab)
            }
            let restored = NotificationNavigationModel(defaults: defaults)
            #expect(restored.visibleTabs == [.settings])
            #expect(restored.selectedTab == .settings)
            for tab in AppTab.allCases where tab != .settings {
                restored.open(tab)
                #expect(restored.presentedTab == tab)
                #expect(restored.selectedTab == .settings)
                #expect(restored.visibleTabs == [.settings])
            }
        }
    }

    @Test func hiddenNotificationAndStashShortcutKeepPreferences() throws {
        try withDefaults { defaults in
            let model = NotificationNavigationModel(defaults: defaults)
            model.setVisible(false, for: .levels)
            model.open(.levels)
            model.open(.stash)
            #expect(model.selectedTab == .stash)
            #expect(model.presentedTab == nil)
            model.setVisible(false, for: .stash)
            model.openNotification(identifier: "fembie.levels.e2Peak.1700000000")
            #expect(model.presentedTab == .levels)
            model.open(.stash)
            #expect(model.presentedTab == .stash)
            model.openNotification(identifier: "unknown")
            #expect(model.presentedTab == .stash)
            model.openNotification(identifier: CheckInReminderScheduler.identifier)
            #expect(model.presentedTab == nil)
            #expect(model.selectedTab == .wellbeing)
            #expect(NotificationNavigationModel(defaults: defaults).hiddenTabs == [.levels, .stash])
        }
    }
}
