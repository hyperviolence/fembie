import Foundation

@testable import fembie

nonisolated enum StashTestSupport {
    static let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
    static let day: TimeInterval = 86_400
    static let product = StashProduct(
        form: .injection, formulation: EstradiolType.estradiolEnanthate.displayName)

    static func date(_ days: Double) -> Date { start.addingTimeInterval(days * day) }

    static func lot(
        quantity: Double = 10, opened: Double = 0, expiry: Double = 100,
        concentration: Double = 10, product: StashProduct = product,
        unit: StashLot.Unit = .milliliters
    ) -> StashLot {
        StashLot(
            id: UUID(), product: product, name: "Medication", addedAt: date(opened),
            openingQuantity: quantity, concentration: concentration, quantityUnit: unit,
            expiresAt: date(expiry), expiryTimeZone: "UTC")
    }

    static func regimen(start days: Double = -10, dose: Double = 5, interval: Double = 24) throws -> Regimen {
        try Regimen(
            id: UUID(), ester: product.formulation, doseMilligramsOfEster: dose,
            route: .intramuscular, intervalHours: interval, effectiveFrom: date(days),
            effectiveUntil: nil, timeZoneIdentifier: "UTC")
    }

    static func event(
        _ regimen: Regimen, day: Double, adjustment: InjectionAdjustment = .none,
        individual: Bool = false
    ) -> InjectionEvent {
        InjectionEvent(
            id: UUID(), regimenID: regimen.id, scheduledAt: date(day),
            doseMilligramsOfEster: regimen.doseMilligramsOfEster,
            adjustment: adjustment, isIndividual: individual)
    }

    static func intake(day: Double, milligrams: Double, product: StashProduct = product) -> StashIntake {
        StashIntake(
            id: UUID().uuidString, regimenID: UUID(), eventAliases: [UUID()],
            scheduledAt: date(day), administeredAt: date(day), product: product,
            milligrams: milligrams, isActive: true)
    }
}
