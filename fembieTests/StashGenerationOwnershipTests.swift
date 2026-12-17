import Foundation
import Testing

@testable import fembie

struct StashGenerationOwnershipTests {
    private let fixture = StashTestSupport.self

    private func snapshot(_ regimen: Regimen, state: StashState) throws -> SyncSnapshot {
        var result = SyncSnapshot()
        try result.insert(regimen, key: "regimen/\(regimen.id)")
        try result.insertStash(state)
        return result
    }

    private func editedFork(shiftingStart: Bool) throws -> (Regimen, StashState) {
        let original = try fixture.regimen(start: 0)
        let ledger = StashLedger()
        let initial = try ledger.reconciling(
            StashState(lots: [fixture.lot()]), regimens: [original], events: [], now: fixture.date(0))
        var edited = original
        if shiftingStart { edited.effectiveFrom = fixture.date(0.25) } else { edited.intervalHours = 48 }
        let local = try ledger.reconciling(initial, regimens: [edited], events: [], now: fixture.date(0.5))
        let remote = try ledger.reconciling(initial, regimens: [original], events: [], now: fixture.date(1.5))
        let merged = try SyncSnapshot.merge(
            local: snapshot(edited, state: local), remote: snapshot(original, state: remote),
            baseline: snapshot(original, state: initial))
        let state = try ledger.reconciling(
            try #require(try merged.stashState()), regimens: [edited], events: [], now: fixture.date(1.5))
        return (edited, state)
    }

    @Test(arguments: [false, true]) func obsoleteAssumptionsRetainRetirementAcrossBackupAndSync(shiftingStart: Bool)
        throws {
        let (regimen, state) = try editedFork(shiftingStart: shiftingStart)
        let obsolete = try #require(state.intakes.first { $0.scheduledAt == fixture.date(1) })
        #expect(!obsolete.isActive)
        #expect(obsolete.lastAdjustment == .none)
        #expect(obsolete.supersededByGenerationID != nil)
        let expected = shiftingStart ? [fixture.date(1.25)] : []
        #expect(state.intakes.filter(\.isActive).map(\.scheduledAt) == expected)
        let backup = DataExport(regimens: [regimen], injectionEvents: [], checkIns: [], stash: state)
        let restored = try #require(
            DataImportValidator().decodeAndValidate(JSONEncoder().encode(backup)).stash)
        #expect(restored == state)
        let encoded = try snapshot(regimen, state: restored)
        #expect(try SyncSnapshot.merge(local: encoded, remote: encoded, baseline: encoded) == encoded)
    }

    @Test func laterABAEditCannotRevivePastRetiredAssumption() throws {
        var (regimen, state) = try editedFork(shiftingStart: false)
        regimen.intervalHours = 24
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(1.75))
        #expect(state.intakes.filter(\.isActive).isEmpty)
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(2.25))
        #expect(state.intakes.filter(\.isActive).map(\.scheduledAt) == [fixture.date(2)])
    }

    @Test func genuinelyFutureABAOccurrenceCanBeScheduledAgain() throws {
        var (regimen, state) = try editedFork(shiftingStart: false)
        regimen.intervalHours = 24
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(0.75))
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(1.25))
        let intake = try #require(state.intakes.first { $0.scheduledAt == fixture.date(1) })
        #expect(intake.isActive)
        #expect(intake.supersededByGenerationID == nil)
    }

    @Test func explicitCorrectionCanRestoreRetiredActualAdministration() throws {
        var (regimen, state) = try editedFork(shiftingStart: false)
        let retired = try #require(state.intakes.first)
        let event = InjectionEvent(
            id: try #require(retired.eventAliases.first), regimenID: regimen.id,
            scheduledAt: retired.scheduledAt, doseMilligramsOfEster: retired.milligrams,
            adjustment: .moved(actualAt: fixture.date(1)))
        regimen.injectionEvents = [event]
        state = try StashLedger().reconciling(
            state, regimens: [regimen], events: [], now: fixture.date(1.75))
        let actual = try #require(state.intakes.first { $0.eventAliases.contains(event.id) })
        #expect(actual.isActive)
        #expect(actual.administeredAt == fixture.date(1))
        #expect(actual.supersededByGenerationID == nil)
    }

    @Test func retirementMustReferenceAnOwnedGeneration() throws {
        var (_, state) = try editedFork(shiftingStart: false)
        state.intakes[0].supersededByGenerationID = UUID().uuidString
        #expect(throws: StashError.self) { try state.validate() }
    }

    @Test func undoneFutureBaselineDoesNotProtectObsoleteAssumption() throws {
        var original = try fixture.regimen(start: 0)
        original.injectionEvents = [
            fixture.event(original, day: 2, adjustment: .moved(actualAt: fixture.date(0.25)))
        ]
        let ledger = StashLedger()
        let early = try ledger.reconciling(
            StashState(lots: [fixture.lot()]), regimens: [original], events: [], now: fixture.date(0.25))
        original.injectionEvents[0].adjustment = .none
        let undone = try ledger.reconciling(
            early, regimens: [original], events: [], now: fixture.date(0.3))
        #expect(undone.intakes.filter(\.isActive).isEmpty)
        var edited = original
        edited.intervalHours = 72
        edited.injectionEvents = []
        let local = try ledger.reconciling(undone, regimens: [edited], events: [], now: fixture.date(0.5))
        let remote = try ledger.reconciling(undone, regimens: [original], events: [], now: fixture.date(2.5))
        let merged = try SyncSnapshot.merge(
            local: snapshot(edited, state: local), remote: snapshot(original, state: remote),
            baseline: snapshot(original, state: undone))
        let final = try ledger.reconciling(
            try #require(try merged.stashState()), regimens: [edited], events: [], now: fixture.date(2.5))
        #expect(final.intakes.filter(\.isActive).isEmpty)
    }
}
