import Foundation

nonisolated struct StashNotificationPlan: Sendable {
    var desired: [StashNotificationCandidate]
    var identifiersToRemove: Set<String>
    var additions: [StashNotificationCandidate]
}
