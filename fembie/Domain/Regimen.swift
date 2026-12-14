import Foundation

/// One independently scheduled treatment that can overlap other regimens.
nonisolated struct Regimen: Identifiable, Codable, Sendable {
    let id: UUID
    var ester: String
    var doseMilligramsOfEster: Double
    var route: EstradiolRoute
    var intervalHours: Double
    var effectiveFrom: Date
    var effectiveUntil: Date?
    var timeZoneIdentifier: String
    var injectionEvents: [InjectionEvent] = []
    var color: RegimenColor?
    /// Optional for compatibility with JSON written before standalone doses existed.
    var individualDoseOnly: Bool?
    /// Legacy storage names remain for file compatibility; P4 amounts are active progesterone mg.
    var substance: RegimenSubstance?

    /// Nil disables suggestions without removing recorded event sides.
    var firstInjectionSide: InjectionSide?

    var supportsInjectionSides: Bool {
        treatment == .estradiol && (route == .intramuscular || route == .subcutaneous)
    }

    var hasInjectionSideMetadata: Bool {
        firstInjectionSide != nil || injectionEvents.contains { $0.injectionSide != nil }
    }

    var requiredSyncVersion: Int {
        hasInjectionSideMetadata ? 3 : (treatment == .progesterone ? 2 : 1)
    }

    var treatment: RegimenSubstance { substance ?? .estradiol }

    var isRecurring: Bool { individualDoseOnly != true }

    init(id: UUID, ester: String, doseMilligramsOfEster: Double, route: EstradiolRoute, intervalHours: Double,
         effectiveFrom: Date, effectiveUntil: Date?, timeZoneIdentifier: String, color: RegimenColor? = nil,
         substance: RegimenSubstance? = nil) throws {
        self.id = id
        self.ester = ester
        self.route = route
        self.doseMilligramsOfEster = doseMilligramsOfEster
        self.intervalHours = intervalHours
        self.effectiveFrom = effectiveFrom
        self.effectiveUntil = effectiveUntil
        self.timeZoneIdentifier = timeZoneIdentifier
        self.color = color
        self.substance = substance
        try validate()
    }

    func validate() throws {
        try validateInjectionSideMetadata()
        if treatment == .progesterone {
            guard ester == RegimenSubstance.progesteroneFormulation, route == .oral else {
                throw RegimenValidationError.invalidSchedule
            }
        }
        guard doseMilligramsOfEster.isFinite, doseMilligramsOfEster > 0 else {
            throw RegimenValidationError.invalidDose
        }
        guard intervalHours.isFinite, intervalHours > 0,
              (intervalHours * 3600).isFinite else {
            throw RegimenValidationError.invalidInterval
        }
        guard effectiveFrom.timeIntervalSinceReferenceDate.isFinite else {
            throw RegimenValidationError.invalidSchedule
        }
        if let until = effectiveUntil {
            guard until.timeIntervalSinceReferenceDate.isFinite, until > effectiveFrom else {
                throw RegimenValidationError.invalidSchedule
            }
        }
        guard TimeZone(identifier: timeZoneIdentifier) != nil,
              Set(injectionEvents.map(\.id)).count == injectionEvents.count else {
            throw RegimenValidationError.invalidSchedule
        }
        guard isRecurring || injectionEvents.allSatisfy(\.isIndividual) else {
            throw RegimenValidationError.invalidSchedule
        }
        for event in injectionEvents {
            try event.validate(for: id)
        }
    }

    private func validateInjectionSideMetadata() throws {
        guard supportsInjectionSides || !hasInjectionSideMetadata else {
            throw RegimenValidationError.invalidSchedule
        }
    }

    func isEffective(at date: Date) -> Bool {
        isRecurring && effectiveFrom <= date && (effectiveUntil.map { date < $0 } ?? true)
    }
}
