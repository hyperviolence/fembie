import Foundation

nonisolated struct StashWarning: Identifiable, Equatable, Sendable {
    static let identifierPrefix = "fembie.stash."
    var id: String
    var title: String
    var message: String
    var notifyAt: Date
    /// A recovered coverage window can schedule a new alert without changing episode identity.
    var rearmsDeliveredEpisode = false
}
