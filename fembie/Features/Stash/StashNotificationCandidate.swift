import Foundation

nonisolated struct StashNotificationCandidate: Identifiable, Sendable {
    var warning: StashWarning
    var timestamp: Date
    var id: String { warning.id }
}
