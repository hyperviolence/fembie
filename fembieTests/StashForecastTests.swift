import Foundation
import Testing

@testable import fembie

struct StashForecastTests {
    private let fixture = StashTestSupport.self

    @Test func overlappingRegimensSharePoolAndForecastIsDeterministic() throws {
        let first = try fixture.regimen(start: 0, dose: 10)
        let second = try fixture.regimen(start: 0, dose: 10)
        let state = StashState(lots: [fixture.lot(quantity: 1.5)])
        let forecast = StashForecaster().forecast(
            state: state, regimens: [first, second], events: [], now: fixture.date(0))
        #expect(forecast.firstUncoveredByProduct[fixture.product] == fixture.date(1))
        #expect(forecast.coverage.values.contains(.depleted(firstUncovered: fixture.date(1))))
        let reordered = StashForecaster().forecast(
            state: state, regimens: [second, first], events: [], now: fixture.date(0))
        #expect(forecast.coverage == reordered.coverage)
    }

    @Test func expiredLotsCannotCoverFutureAndFiniteCourseCompletes() throws {
        var regimen = try fixture.regimen(start: 0)
        regimen.effectiveUntil = fixture.date(2)
        let expired = StashState(lots: [fixture.lot(expiry: 0)])
        let result = StashForecaster().forecast(
            state: expired, regimens: [regimen], events: [], now: fixture.date(0))
        #expect(result.coverage[regimen.id] == .depleted(firstUncovered: fixture.date(1)))
        let covered = StashState(lots: [fixture.lot()])
        #expect(
            StashForecaster().forecast(
                state: covered, regimens: [regimen], events: [],
                now: fixture.date(0)
            ).coverage[regimen.id] == .courseComplete)
    }

    @Test func alreadyTakenEarlyFutureIntakeIsNotForecastTwice() throws {
        var regimen = try fixture.regimen(start: 0)
        let early = fixture.event(regimen, day: 2, adjustment: .moved(actualAt: fixture.date(0.5)))
        regimen.injectionEvents = [early]
        let state = try StashLedger().reconciling(
            StashState(lots: [fixture.lot(quantity: 1)]),
            regimens: [regimen], events: [], now: fixture.date(0.5))
        let result = StashForecaster().forecast(
            state: state, regimens: [regimen], events: [], now: fixture.date(0.5))
        #expect(result.coverage[regimen.id] == .depleted(firstUncovered: fixture.date(3)))
    }

    @Test func capsuleStrengthMismatchIsUnavailable() throws {
        let product = StashProduct(
            form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
        let regimen = try Regimen(
            id: UUID(), ester: product.formulation, doseMilligramsOfEster: 50,
            route: .oral, intervalHours: 24, effectiveFrom: fixture.date(0),
            effectiveUntil: nil, timeZoneIdentifier: "UTC", substance: .progesterone)
        let state = StashState(lots: [fixture.lot(concentration: 100, product: product, unit: .units)])
        let result = StashForecaster().forecast(
            state: state, regimens: [regimen], events: [], now: fixture.date(0))
        #expect(result.coverage[regimen.id] == .unavailable)
    }

    @Test func calendarMonthsRespectMonthEndAndExpiryUsesStoredZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let march = try Date("2024-03-31T12:00:00Z", strategy: .iso8601)
        let february = try Date("2024-02-29T12:00:00Z", strategy: .iso8601)
        #expect(StashLeadTime(value: 1, unit: .months).date(before: march, calendar: calendar) == february)
        #expect(
            StashLeadTime(value: 2, unit: .weeks).date(before: march, calendar: calendar)
                == calendar.date(byAdding: .day, value: -14, to: march))
        var lot = fixture.lot()
        lot.expiryTimeZone = "Pacific/Auckland"
        let state = StashState(lots: [lot])
        let forecast = StashForecastResult(current: StashAllocator().allocate(lots: [lot], intakes: []))
        let warnings = StashWarningPlanner().warnings(state: state, forecast: forecast, calendar: calendar)
        #expect(warnings.count == 1)
        #expect(warnings[0].id.contains(lot.id.uuidString))
    }

    @Test func stockDraftRequiresMatchingDimensionsAndPreservesExpiryDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        var draft = StashLotDraft(quantity: 2, concentration: 10, bestBefore: fixture.date(1))
        let lot = try draft.makeLot(now: fixture.date(0), calendar: calendar)
        #expect(lot.addedAt == fixture.date(0))
        #expect(
            lot.expiresAt
                == calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: draft.bestBefore)))
        #expect(lot.expiryTimeZone == calendar.timeZone.identifier)
        draft.form = .gel
        draft.unit = .grams
        #expect(try draft.makeLot(now: fixture.date(0)).quantityUnit == .grams)
        draft.form = .oralProgesterone
        #expect(throws: StashError.self) { try draft.makeLot(now: fixture.date(0)) }
        draft.unit = .units
        draft.quantity = 1.5
        #expect(throws: StashError.self) { try draft.makeLot(now: fixture.date(0)) }
    }
}
