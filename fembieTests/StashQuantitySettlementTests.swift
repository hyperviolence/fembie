import Foundation
import Testing

@testable import fembie

struct StashQuantitySettlementTests {
    private let fixture = StashTestSupport.self

    private func pendingFuture() throws -> (Regimen, StashState) {
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [fixture.event(regimen, day: 2, adjustment: .skipped)]
        let ledger = StashLedger()
        let skipped = try ledger.reconciling(
            StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(0.5))
        regimen.injectionEvents[0].adjustment = .none
        let pending = try ledger.reconciling(
            skipped, regimens: [regimen], events: [], now: fixture.date(0.6))
        #expect(pending.intakes.first?.hasSettledQuantity == false)
        return (regimen, pending)
    }

    private func snapshot(_ regimen: Regimen, state: StashState) throws -> SyncSnapshot {
        var result = SyncSnapshot()
        try result.insert(regimen, key: "regimen/\(regimen.id)")
        try result.insertStash(state)
        return result
    }

    @Test func neverConsumedPlaceholderAdoptsNewFutureDoseLocally() throws {
        var (regimen, state) = try pendingFuture()
        let alias = try #require(state.intakes.first?.eventAliases.first)
        regimen.doseMilligramsOfEster = 10
        let previous = regimen.injectionEvents[0]
        regimen.injectionEvents[0] = InjectionEvent(
            id: previous.id, regimenID: regimen.id, scheduledAt: previous.scheduledAt,
            doseMilligramsOfEster: 10, adjustment: previous.adjustment,
            isIndividual: previous.isIndividual, injectionSide: previous.injectionSide)
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(0.75))
        #expect(state.intakes.first?.milligrams == 10)
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(2.5))
        let actual = try #require(state.intakes.first { $0.eventAliases.contains(alias) })
        #expect(actual.milligrams == 10)
        #expect(actual.isActive)
        #expect(actual.hasSettledQuantity)
    }

    @Test func neverConsumedBaselineAdoptsWinningFutureDoseOffline() throws {
        let (original, pending) = try pendingFuture()
        var edited = original
        edited.doseMilligramsOfEster = 10
        edited.injectionEvents = []
        let ledger = StashLedger()
        let local = try ledger.reconciling(pending, regimens: [edited], events: [], now: fixture.date(0.75))
        let remote = try ledger.reconciling(pending, regimens: [original], events: [], now: fixture.date(2.5))
        let merged = try SyncSnapshot.merge(
            local: snapshot(edited, state: local), remote: snapshot(original, state: remote),
            baseline: snapshot(original, state: pending))
        let state = try ledger.reconciling(
            try #require(try merged.stashState()), regimens: [edited], events: [], now: fixture.date(2.5))
        let actual = try #require(state.intakes.first { $0.scheduledAt == fixture.date(2) })
        #expect(actual.isActive)
        #expect(actual.milligrams == 10)
    }

    @Test func refundedHistoricalQuantityRemainsFrozenWhenCorrectedAfterDoseEdit() throws {
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [fixture.event(regimen, day: 1)]
        let ledger = StashLedger()
        var state = try ledger.reconciling(
            StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(1.25))
        regimen.injectionEvents[0].adjustment = .skipped
        state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(1.5))
        #expect(state.intakes.first?.hasSettledQuantity == true)
        regimen.doseMilligramsOfEster = 10
        let previous = regimen.injectionEvents[0]
        regimen.injectionEvents[0] = InjectionEvent(
            id: previous.id, regimenID: regimen.id, scheduledAt: previous.scheduledAt,
            doseMilligramsOfEster: 10, adjustment: previous.adjustment,
            isIndividual: previous.isIndividual, injectionSide: previous.injectionSide)
        state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(1.75))
        regimen.injectionEvents[0].adjustment = .none
        state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(2.5))
        let actual = try #require(state.intakes.first { $0.scheduledAt == fixture.date(1) })
        #expect(actual.isActive)
        #expect(actual.milligrams == 5)
        #expect(actual.hasSettledQuantity)
    }
}
