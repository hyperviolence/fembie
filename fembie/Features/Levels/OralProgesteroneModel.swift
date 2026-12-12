import Foundation

/// Primary 100 mg fit from Research/Progesterone. These are phenomenological shape rates.
nonisolated struct OralProgesteroneModel: Sendable {
    static let baseline = 0.3
    static let slowRate = 0.857248785473437
    static let fastRate = 0.8658212735014442
    static let scale = 325.149811744454

    /// The observed support is 0.5–24 h. Baseline is assumed, not measured.
    func singleDoseConcentration(hours: Double) throws -> Double {
        guard hours.isFinite, (0.5...24).contains(hours) else {
            throw RegimenValidationError.invalidSchedule
        }
        return Self.baseline + Self.scale * exp(-Self.slowRate * hours)
            * -expm1(-(Self.fastRate - Self.slowRate) * hours)
    }
}
