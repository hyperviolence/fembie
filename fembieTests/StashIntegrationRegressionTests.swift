import Foundation
import Synchronization
import Testing

@testable import fembie

struct StashIntegrationRegressionTests {
    let fixture = StashTestSupport.self
    @Test func legacyImportSettlesElapsedBeforeRebase() async throws {
        let url = URL.temporaryDirectory.appending(path: "reviewLegacy-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = Mutex(StashTestSupport.date(0))
        let repo = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
        try await repo.save(fixture.regimen(start: 0))
        try await repo.saveStashLot(fixture.lot())
        clock.withLock { $0 = fixture.date(2) }
        try await repo.replaceTrackingData(
            regimens: [], injectionEvents: [], checkIns: [], stash: nil, at: fixture.date(2))
        let state = try await repo.stashState()
        #expect(state.intakes.count == 2)
    }
    @Test func resetDoesNotResurrectOfflinePreResetLot() throws {
        let old = fixture.lot()
        let offline = fixture.lot(opened: 1)
        let initial = StashState(lots: [old])
        var reset = initial
        reset.lots = []
        reset.intakes = []
        reset.resetAt = fixture.date(2)
        reset.rebase(at: fixture.date(2))
        var offlineState = initial
        offlineState.lots.append(offline)
        var base = SyncSnapshot()
        try base.insertStash(initial)
        var local = SyncSnapshot()
        try local.insertStash(reset)
        var remote = SyncSnapshot()
        try remote.insertStash(offlineState)
        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: base)
        #expect(try merged.stashState()?.lots.isEmpty == true)
    }
    @Test func shortageWarningEpisodeSurvivesElapsedUncoveredDose() throws {
        let regimen = try fixture.regimen(start: 0)
        let ledger = StashLedger()
        let before = try ledger.reconciling(
            StashState(lots: [fixture.lot(quantity: 0)]), regimens: [regimen], events: [], now: fixture.date(0.5))
        let after = try ledger.reconciling(before, regimens: [regimen], events: [], now: fixture.date(1.5))
        let first = StashWarningPlanner().warnings(
            state: before,
            forecast: StashForecaster().forecast(
                state: before, regimens: [regimen], events: [], now: fixture.date(0.5)))
        let second = StashWarningPlanner().warnings(
            state: after,
            forecast: StashForecaster().forecast(
                state: after, regimens: [regimen], events: [], now: fixture.date(1.5)))
        #expect(first.first?.id == second.first?.id)
    }
    @Test func offlineSkipCorrectionSurvivesUnrelatedRegimenEdit() throws {
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [fixture.event(regimen, day: 1)]
        let ledger = StashLedger()
        let initial = try ledger.reconciling(
            StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(1))
        var skipped = regimen
        skipped.injectionEvents[0].adjustment = .skipped
        let skipState = try ledger.reconciling(initial, regimens: [skipped], events: [], now: fixture.date(1))
        var edited = regimen
        edited.doseMilligramsOfEster = 10
        let editState = try ledger.reconciling(initial, regimens: [edited], events: [], now: fixture.date(1))
        var base = SyncSnapshot()
        try base.insert(regimen, key: "regimen/\(regimen.id)")
        try base.insertStash(initial)
        var local = SyncSnapshot()
        try local.insert(skipped, key: "regimen/\(regimen.id)")
        try local.insertStash(skipState)
        var remote = SyncSnapshot()
        try remote.insert(edited, key: "regimen/\(regimen.id)")
        try remote.insertStash(editState)
        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: base)
        let state = try #require(try merged.stashState())
        #expect(state.intakes.first?.isActive == false)
        let reconciled = try ledger.reconciling(
            state, regimens: merged.values(Regimen.self, prefix: "regimen/"), events: [], now: fixture.date(1)
        )
        #expect(reconciled.intakes.first?.isActive == false)
    }
    @Test func validExportAboveTenThousandLedgerEntriesRestores() throws {
        var state = StashState()
        for _ in 0..<10_001 {
            let alias = UUID()
            var intake = fixture.intake(day: 1, milligrams: 5)
            intake.id = "individual/\(alias)"
            intake.eventAliases = [alias]
            state.intakes.append(intake)
        }
        try state.validate()
        let data = try JSONEncoder().encode(
            DataExport(regimens: [], injectionEvents: [], checkIns: [], stash: state))
        #expect(data.count < DataImportValidator.maximumFileSize)
        _ = try DataImportValidator().decodeAndValidate(data)
    }

}
