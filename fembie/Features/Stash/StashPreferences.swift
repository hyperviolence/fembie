import Foundation

nonisolated struct StashPreferences: Codable, Equatable, Sendable {
    var notificationsEnabled = false
    var depletionLead = StashLeadTime()
    var expiryWarningsEnabled = true
    var expiryLead = StashLeadTime(value: 1, unit: .months)

    func validate() throws {
        try depletionLead.validate()
        try expiryLead.validate()
    }
}
