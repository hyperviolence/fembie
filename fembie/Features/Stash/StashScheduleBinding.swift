import CryptoKit
import Foundation

/// A deterministic schedule generation and its activation frontier survive regenerated event UUIDs.
nonisolated struct StashScheduleBinding: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var predecessorID: String?
    var configuration: String
    var regimenID: UUID
    var activatedAt: Date
    var closedAt: Date?
    var reconciledThrough: Date?

    static func revision(of regimen: Regimen) -> String {
        [
            regimen.id.uuidString, regimen.ester, regimen.route.rawValue,
            regimen.treatment.rawValue, String(regimen.effectiveFrom.timeIntervalSinceReferenceDate),
            String(regimen.intervalHours), String(regimen.doseMilligramsOfEster)
        ].joined(separator: "|")
    }

    static func generation(configuration: String, predecessor: String?) -> String {
        let bytes = SHA256.hash(data: Data("\(predecessor ?? "opening")|\(configuration)".utf8))
        return bytes.map { String($0, radix: 16) }.joined(separator: "-")
    }

    static func intakeID(_ event: InjectionEvent, regimen: Regimen, generation: String) -> String {
        if event.isIndividual { return "individual/\(event.id)" }
        let position =
            event.scheduledAt.timeIntervalSince(regimen.effectiveFrom) / (regimen.intervalHours * 3600)
        let expected = regimen.effectiveFrom.addingTimeInterval(
            position.rounded() * (regimen.intervalHours * 3600))
        guard position.isFinite, position >= 0, expected == event.scheduledAt else {
            return "individual/\(event.id)"
        }
        return "\(generation)/\(position.rounded())"
    }
}
