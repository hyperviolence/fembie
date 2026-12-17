import Foundation

nonisolated struct StashSyncMetadata: Codable, Equatable, Sendable {
    var reconciliationFloor: Date?
    var resetAt: Date?
    var preferences: StashPreferences
}
