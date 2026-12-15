import Foundation
@testable import fembie

nonisolated enum InjectionSideTestSupport {
    static let start = Date(timeIntervalSinceReferenceDate: 721_692_800.1234567)
    static let now = start.addingTimeInterval(10 * 86_400)

    static func regimen(side: InjectionSide? = .left) throws -> Regimen {
        var value = try Regimen(id: UUID(), ester: "Estradiol Enanthate (EEn)", doseMilligramsOfEster: 4,
                                route: .intramuscular, intervalHours: 24, effectiveFrom: start,
                                effectiveUntil: nil, timeZoneIdentifier: "UTC")
        value.firstInjectionSide = side
        return try InjectionSchedule().extending(value, through: now.addingTimeInterval(5 * 86_400))
    }

    static func event(in regimen: Regimen, day: Double, side: InjectionSide?,
                      adjustment: InjectionAdjustment = .confirmed, individual: Bool = false) -> InjectionEvent {
        InjectionEvent(id: UUID(), regimenID: regimen.id, scheduledAt: start.addingTimeInterval(day * 86_400),
                       doseMilligramsOfEster: 4, adjustment: adjustment, isIndividual: individual, injectionSide: side)
    }
}
