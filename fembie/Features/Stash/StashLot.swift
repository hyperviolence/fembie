import Foundation

/// Opening quantity is the amount remaining at addition, never the original package size.
nonisolated struct StashLot: Identifiable, Codable, Equatable, Sendable {
    enum Unit: String, Codable, CaseIterable, Sendable {
        case milliliters, grams, units
        var label: String {
            switch self {
            case .milliliters: "mL"
            case .grams: "g"
            case .units: "units"
            }
        }
    }

    var id: UUID
    var product: StashProduct
    var name: String
    var addedAt: Date
    var openingQuantity: Double
    /// mg per mL, mg per g, or mg per unit, according to quantityUnit.
    var concentration: Double
    var quantityUnit: Unit
    /// Exclusive expiry instant: start of the day after the chosen best-before date in expiryTimeZone.
    var expiresAt: Date
    var expiryTimeZone: String
    var permitsFractionalUnits = false
    var removedAt: Date?
    /// Marks an addition made after this reset, even if the device clock moved backwards.
    var resetBoundary: Date?

    func validate() throws {
        try product.validate()
        guard resetBoundary.map({ $0.timeIntervalSinceReferenceDate.isFinite }) ?? true else {
            throw StashError.invalidData
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            openingQuantity.isFinite, openingQuantity >= 0,
            concentration.isFinite, concentration > 0,
            removedAt.map({ $0.timeIntervalSinceReferenceDate.isFinite && $0 >= addedAt }) ?? true,
            addedAt.timeIntervalSinceReferenceDate.isFinite,
            expiresAt.timeIntervalSinceReferenceDate.isFinite,
            TimeZone(identifier: expiryTimeZone) != nil,
            product.form == .oralProgesterone || !permitsFractionalUnits,
            product.form != .injection || quantityUnit == .milliliters,
            product.form != .oralProgesterone || quantityUnit == .units,
            product.form != .gel || quantityUnit != .units,
            quantityUnit != .units || permitsFractionalUnits || openingQuantity.rounded() == openingQuantity
        else {
            throw StashError.invalidData
        }
    }

    func quantity(for milligrams: Double) -> Double? {
        let quantity = milligrams / concentration
        guard quantity.isFinite, quantity > 0 else { return nil }
        if quantityUnit == .units, !permitsFractionalUnits,
            abs(quantity - quantity.rounded()) > 0.000_000_1 {
            return nil
        }
        return quantity
    }
}
