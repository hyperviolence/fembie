import Foundation

nonisolated struct LabResult: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let test: LabTest
    let value: Double
    let unit: String
    let recordedAt: Date

    func validate() throws {
        guard value.isFinite, value >= 0 else { throw LabResultValidationError.invalidValue }
        guard !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LabResultValidationError.missingUnit
        }
        guard recordedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw LabResultValidationError.invalidDate
        }
    }
}
