import Foundation
import Testing
import UserNotifications

@testable import fembie

@MainActor
struct StashNotificationTests {
    private let fixture = StashTestSupport.self

    private func warning(_ index: Int, date: Date) -> StashWarning {
        StashWarning(
            id: "\(StashWarning.identifierPrefix)\(index)", title: "Stash running low",
            message: "Estimated stock", notifyAt: date)
    }

    @Test func episodeDoesNotRepeatAfterTriggerAndRearmsAfterRecovery() {
        let now = fixture.date(0)
        let warning = warning(1, date: now)
        let first = StashNotificationPlanner().plan(
            warnings: [warning], pending: [], remembered: [:], now: now)
        #expect(first.additions.count == 1)
        let trigger = first.desired[0].timestamp
        let after = StashNotificationPlanner().plan(
            warnings: [warning], pending: [], remembered: [warning.id: trigger],
            now: now.addingTimeInterval(60))
        #expect(after.additions.isEmpty)
        let rearmed = StashNotificationPlanner().plan(
            warnings: [warning], pending: [], remembered: [:], now: now.addingTimeInterval(60))
        #expect(rearmed.additions.count == 1)
    }

    @Test func sharedQueueKeepsDoseAndCheckInAndEvictsLatestLevels() {
        let now = fixture.date(0)
        let pending =
            (0..<32).map {
                PendingNotificationSnapshot(
                    identifier: "\(RegimenNotificationEvent.identifierPrefix)\($0)",
                    timestamp: fixture.date(1), body: "Dose")
            }
            + (0..<31).map {
                PendingNotificationSnapshot(
                    identifier: "\(LevelNotificationEvent.identifierPrefix)\($0)",
                    timestamp: fixture.date(Double($0 + 1)), body: "Levels")
            }
        let warnings = (0..<20).map { warning($0, date: fixture.date(Double($0 + 1))) }
        let plan = StashNotificationPlanner().plan(
            warnings: warnings, pending: pending, remembered: [:], now: now)
        #expect(plan.desired.count == 16)
        #expect(plan.identifiersToRemove.count == 16)
        #expect(plan.identifiersToRemove.allSatisfy { $0.hasPrefix(LevelNotificationEvent.identifierPrefix) })
        #expect(pending.count - plan.identifiersToRemove.count + plan.additions.count == 63)
    }

    @Test func doseExpansionEvictsStashBeforeAnyForeignRequest() {
        let now = fixture.date(0)
        let pending =
            (0..<40).map {
                PendingNotificationSnapshot(
                    identifier: "\(StashWarning.identifierPrefix)\($0)",
                    timestamp: fixture.date(Double($0 + 1)), body: "Stash")
            } + [
                PendingNotificationSnapshot(
                    identifier: CheckInReminderScheduler.identifier, timestamp: nil, body: "Check-in")
            ]
        let events = (0..<32).map { index in
            RegimenNotificationEvent(
                injectionID: UUID(), injectionAt: fixture.date(Double(index + 1)),
                timestamp: now.addingTimeInterval(Double(index + 1)))
        }
        let plan = NotificationQueuePlanner.regimen(events: events, pending: pending, now: now)
        #expect(plan.desired.count == 32)
        #expect(plan.identifiersToRemove.count == 9)
        #expect(plan.identifiersToRemove.allSatisfy { $0.hasPrefix(StashWarning.identifierPrefix) })
    }

    @Test func fullForeignQueueSchedulesNothingAndChangedTriggerReplacesOwned() {
        let now = fixture.date(0)
        let full = (0..<64).map {
            PendingNotificationSnapshot(identifier: "foreign\($0)", timestamp: nil, body: "Foreign")
        }
        let warning = warning(1, date: fixture.date(1))
        #expect(
            StashNotificationPlanner().plan(warnings: [warning], pending: full, remembered: [:], now: now)
                .desired.isEmpty)
        let old = PendingNotificationSnapshot(
            identifier: warning.id, timestamp: fixture.date(2), body: warning.message)
        #expect(
            StashNotificationPlanner().plan(warnings: [warning], pending: [old], remembered: [:], now: now)
                .additions.count == 1)
    }

    @Test func requestUsesFixedUTCTriggerAndStashNavigation() throws {
        let warning = warning(1, date: fixture.date(1))
        let request = StashNotificationScheduler.request(
            StashNotificationCandidate(warning: warning, timestamp: warning.notifyAt))
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(!trigger.repeats)
        #expect(trigger.dateComponents.timeZone == .gmt)
        #expect(request.content.body.contains("Estimated"))
        #expect(AppTab.notificationDestination(for: request.identifier) == .stash)
    }
}
