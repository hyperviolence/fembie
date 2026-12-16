import Foundation
import UserNotifications

@MainActor
final class StashNotificationScheduler: StashNotificationScheduling {
    private let center: UNUserNotificationCenter
    private let settings: UserDefaults
    private var revision = 0
    private static let episodesKey = "stashNotificationEpisodes"

    init(center: UNUserNotificationCenter = .current(), settings: UserDefaults = .standard) {
        self.center = center
        self.settings = settings
    }

    func requestAuthorization() async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return try await center.requestAuthorization(options: [.alert, .sound])
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        @unknown default: return false
        }
    }

    func replace(warnings: [StashWarning], enabled: Bool, now: Date) async throws {
        revision += 1
        let revision = revision
        _ = try await NotificationSchedulingCoordinator.shared.run {
            guard self.revision == revision else { return 0 }
            let pending = await self.center.pendingNotificationRequests()
            guard self.revision == revision else { return 0 }
            let owned = pending.filter { $0.identifier.hasPrefix(StashWarning.identifierPrefix) }
            var remembered =
                self.settings.data(forKey: Self.episodesKey)
                .flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
            let activeIDs = Set(warnings.map(\.id))
            remembered = remembered.filter { activeIDs.contains($0.key) }
            guard enabled else {
                self.center.removePendingNotificationRequests(withIdentifiers: owned.map(\.identifier))
                self.settings.set(try JSONEncoder().encode(remembered), forKey: Self.episodesKey)
                return 0
            }
            let authorization = await self.center.notificationSettings().authorizationStatus
            guard self.revision == revision else { return 0 }
            guard [.authorized, .provisional, .ephemeral].contains(authorization) else {
                self.center.removePendingNotificationRequests(withIdentifiers: owned.map(\.identifier))
                return 0
            }
            let snapshots = pending.map {
                PendingNotificationSnapshot(
                    identifier: $0.identifier,
                    timestamp: ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
                    body: $0.content.body)
            }
            let plan = StashNotificationPlanner().plan(
                warnings: warnings, pending: snapshots,
                remembered: remembered, now: now)
            self.center.removePendingNotificationRequests(withIdentifiers: Array(plan.identifiersToRemove))
            do {
                for candidate in plan.additions {
                    guard self.revision == revision else { return 0 }
                    try await self.center.add(Self.request(candidate))
                }
            } catch {
                self.center.removePendingNotificationRequests(withIdentifiers: plan.desired.map(\.id))
                throw error
            }
            guard self.revision == revision else { return 0 }
            let desiredIDs = Set(plan.desired.map(\.id))
            remembered = remembered.filter { $0.value <= now || desiredIDs.contains($0.key) }
            for candidate in plan.desired { remembered[candidate.id] = candidate.timestamp }
            self.settings.set(try JSONEncoder().encode(remembered), forKey: Self.episodesKey)
            return plan.desired.count
        }
    }

    func cancel() async {
        revision += 1
        _ = try? await NotificationSchedulingCoordinator.shared.run {
            let pending = await self.center.pendingNotificationRequests()
            self.center.removePendingNotificationRequests(
                withIdentifiers:
                    pending.filter { $0.identifier.hasPrefix(StashWarning.identifierPrefix) }.map(
                        \.identifier))
            return 0
        }
    }

    static func request(_ candidate: StashNotificationCandidate) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "fembie · \(candidate.warning.title)"
        content.body = candidate.warning.message
        content.sound = .default
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: candidate.timestamp)
        parts.timeZone = .gmt
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: candidate.id, content: content, trigger: trigger)
    }
}
