import Foundation

nonisolated struct StashNotificationPlanner: Sendable {
    func plan(
        warnings: [StashWarning], pending: [PendingNotificationSnapshot],
        remembered: [String: Date], now: Date
    ) -> StashNotificationPlan {
        let owned = pending.filter { $0.identifier.hasPrefix(StashWarning.identifierPrefix) }
        let levels = pending.filter { $0.identifier.hasPrefix(LevelNotificationEvent.identifierPrefix) }
        let foreignCount = pending.count - owned.count - levels.count
        let checkInReservation = pending.contains { $0.identifier == CheckInReminderScheduler.identifier } ? 0 : 1
        let capacity = min(16, max(0, 64 - foreignCount - checkInReservation))
        let candidates = warnings.compactMap { warning -> StashNotificationCandidate? in
            if let date = remembered[warning.id], date <= now, !warning.rearmsDeliveredEpisode { return nil }
            if warning.notifyAt > now {
                return StashNotificationCandidate(warning: warning, timestamp: warning.notifyAt)
            }
            if let date = remembered[warning.id] {
                guard date > now else { return nil }
                return StashNotificationCandidate(warning: warning, timestamp: date)
            }
            return StashNotificationCandidate(warning: warning, timestamp: now.addingTimeInterval(1))
        }.sorted {
            if $0.timestamp != $1.timestamp { return $0.timestamp < $1.timestamp }
            return $0.id < $1.id
        }
        let desired = Array(candidates.prefix(capacity))
        let desiredIDs = Set(desired.map(\.id))
        let ownedIDs = Set(owned.map(\.identifier))
        let levelSlots = max(0, 64 - foreignCount - checkInReservation - desired.count)
        let excessLevels = levels.sorted {
            ($0.timestamp ?? .distantFuture) < ($1.timestamp ?? .distantFuture)
        }
        .dropFirst(levelSlots).map(\.identifier)
        let existing = Dictionary(uniqueKeysWithValues: owned.map { ($0.identifier, $0) })
        let additions = desired.filter {
            existing[$0.id]?.timestamp != $0.timestamp || existing[$0.id]?.body != $0.warning.message
        }
        return StashNotificationPlan(
            desired: desired,
            identifiersToRemove: ownedIDs.subtracting(desiredIDs).union(excessLevels),
            additions: additions)
    }
}
