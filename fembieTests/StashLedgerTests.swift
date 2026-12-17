import Foundation
import Testing

@testable import fembie

struct StashLedgerTests {
    private let fixture = StashTestSupport.self
    private let ledger = StashLedger()

    @Test func openingBoundaryAndNextAssumedIntake() throws {
        let regimen = try fixture.regimen()
        let initial = StashState(lots: [fixture.lot()])
        let opening = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(0))
        #expect(opening.intakes.isEmpty)
        let next = try ledger.reconciling(opening, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(next.intakes.count == 1)
        #expect(next.intakes.first?.milligrams == 5)
        #expect(
            StashAllocator().allocate(lots: next.lots, intakes: next.intakes).remaining.values.first == 9.5)
    }

    @Test func assumedConfirmedRegeneratedUUIDDeduplicates() throws {
        var regimen = try fixture.regimen(start: 0)
        let initial = StashState(lots: [fixture.lot()])
        let assumed = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(1))
        regimen.injectionEvents = [fixture.event(regimen, day: 1, adjustment: .confirmed)]
        let manual = try ledger.reconciling(assumed, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(manual.intakes.count == 1)
        #expect(manual.intakes.first?.eventAliases.count == 2)
        let reloaded = try JSONDecoder().decode(StashState.self, from: JSONEncoder().encode(manual))
        let again = try ledger.reconciling(reloaded, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(again == manual)
    }

    @Test func earlyManualUndoReleasesUntilScheduledTime() throws {
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [
            fixture.event(regimen, day: 2, adjustment: .moved(actualAt: fixture.date(1)))
        ]
        let initial = StashState(lots: [fixture.lot()])
        let early = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(early.intakes.first?.isActive == true)
        regimen.injectionEvents[0].adjustment = .none
        let undone = try ledger.reconciling(early, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(undone.intakes.first { $0.scheduledAt == fixture.date(2) }?.isActive == false)
        #expect(undone.intakes.first { $0.scheduledAt == fixture.date(2) }?.administeredAt == fixture.date(2))
        let elapsed = try ledger.reconciling(undone, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(elapsed.intakes.filter(\.isActive).count == 2)
    }

    @Test func skipAndDelayUndoRetainCanonicalQuantity() throws {
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [
            fixture.event(regimen, day: 1, adjustment: .moved(actualAt: fixture.date(2)))
        ]
        let initial = StashState(lots: [fixture.lot()])
        let delayed = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(2))
        let identity = try #require(delayed.intakes.first { $0.scheduledAt == fixture.date(1) }?.id)
        regimen.injectionEvents[0].adjustment = .none
        let undone = try ledger.reconciling(delayed, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(undone.intakes.first { $0.id == identity }?.administeredAt == fixture.date(1))
        regimen.injectionEvents[0].adjustment = .skipped
        let skipped = try ledger.reconciling(undone, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(skipped.intakes.first { $0.id == identity }?.isActive == false)
    }

    @Test func backwardsClockDoesNotUndoAssumedConsumption() throws {
        let regimen = try fixture.regimen(start: 0)
        let initial = StashState(lots: [fixture.lot()])
        let elapsed = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(2))
        let backwards = try ledger.reconciling(elapsed, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(backwards.intakes == elapsed.intakes)
    }

    @Test func doseEditAndABARevisionPreserveSettledAmounts() throws {
        var regimen = try fixture.regimen(start: 0)
        let initial = StashState(lots: [fixture.lot()])
        let elapsed = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(1))
        regimen.doseMilligramsOfEster = 10
        let changed = try ledger.reconciling(elapsed, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(changed.intakes.map(\.milligrams) == [5])
        let next = try ledger.reconciling(changed, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(next.intakes.map(\.milligrams).sorted() == [5, 10])
        regimen.doseMilligramsOfEster = 5
        let returned = try ledger.reconciling(next, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(returned.bindings.count == 3)
        #expect(Set(returned.bindings.map(\.id)).count == 3)
        #expect(returned.intakes.count == 2)
    }

    @Test func deletionPreservesHistoryAndClosesBinding() throws {
        let regimen = try fixture.regimen(start: 0)
        let elapsed = try ledger.reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [], now: fixture.date(1))
        let deleted = try ledger.reconciling(elapsed, regimens: [], events: [], now: fixture.date(2))
        #expect(deleted.intakes == elapsed.intakes)
        #expect(deleted.bindings.first?.closedAt == fixture.date(2))
    }

    @Test func longLivedHourlyScheduleUsesOpeningAndIncrementalFrontier() throws {
        let regimen = try fixture.regimen(start: -1_000, interval: 1)
        let initial = StashState(lots: [fixture.lot()])
        let first = try ledger.reconciling(initial, regimens: [regimen], events: [], now: fixture.date(1))
        #expect(first.intakes.count == 24)
        let next = try ledger.reconciling(first, regimens: [regimen], events: [], now: fixture.date(2))
        #expect(next.intakes.count == 48)
    }

    @Test func legacyRestoreFrontierPreventsHistoricalReplay() throws {
        let regimen = try fixture.regimen(start: -100)
        let state = StashState(lots: [fixture.lot()], reconciliationFloor: fixture.date(5))
        let restored = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(5))
        #expect(restored.intakes.isEmpty)
        let next = try ledger.reconciling(restored, regimens: [regimen], events: [], now: fixture.date(6))
        #expect(next.intakes.count == 1)
    }

    @Test func offGridSeparateHistoryNeverAliasesNearbyRecurringOccurrence() throws {
        let regimen = try fixture.regimen(start: 0)
        let separate = fixture.event(regimen, day: 1.25, adjustment: .confirmed)
        let state = try ledger.reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [separate], now: fixture.date(2))
        #expect(state.intakes.count == 3)
        #expect(state.intakes.contains { $0.id == "individual/\(separate.id)" })
        #expect(state.intakes.filter { $0.scheduledAt == fixture.date(1) }.count == 1)
    }

}
