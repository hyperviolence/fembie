import Foundation

nonisolated struct StashLotDraft: Sendable {
    var form: StashProduct.Form = .injection
    var ester: EstradiolType = .estradiolEnanthate
    var unit: StashLot.Unit = .milliliters
    var name = ""
    var quantity: Double?
    var concentration: Double?
    var bestBefore = Date()

    func makeLot(now: Date, calendar: Calendar = .current) throws -> StashLot {
        guard let quantity, let concentration else { throw StashError.invalidData }
        let formulation =
            form == .injection
            ? ester.displayName
            : form == .gel ? EstradiolType.estradiolGel.displayName : RegimenSubstance.progesteroneFormulation
        guard let expiry = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: bestBefore))
        else {
            throw StashError.invalidData
        }
        let lot = StashLot(
            id: UUID(), product: StashProduct(form: form, formulation: formulation),
            name: name.isEmpty ? formulation : name, addedAt: now, openingQuantity: quantity,
            concentration: concentration, quantityUnit: unit, expiresAt: expiry,
            expiryTimeZone: calendar.timeZone.identifier)
        try lot.validate()
        return lot
    }
}
