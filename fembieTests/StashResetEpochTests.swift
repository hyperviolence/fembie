import Foundation
import Synchronization
import Testing

@testable import fembie

struct StashResetEpochTests {
    private let fixture = StashTestSupport.self

    @Test func explicitResetReplacesLegacyFrontierAndStaleSyncCannotRestoreIt() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashResetRestore-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = Mutex(StashTestSupport.date(0))
        let repository = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
        var regimen = try fixture.regimen(start: 0)
        try await repository.save(regimen)
        try await repository.saveStashLot(fixture.lot())
        clock.withLock { $0 = fixture.date(5) }
        try await repository.replaceTrackingData(
            regimens: [regimen], injectionEvents: [], checkIns: [], stash: nil, at: fixture.date(5))
        let previousEpoch = try await repository.syncSnapshot()
        #expect(try previousEpoch.stashState()?.reconciliationFloor == fixture.date(5))
        clock.withLock { $0 = fixture.date(2) }
        try await repository.resetStash(at: fixture.date(2))
        let newLot = fixture.lot(opened: 2)
        try await repository.saveStashLot(newLot)
        clock.withLock { $0 = fixture.date(3) }
        regimen.injectionEvents = [fixture.event(regimen, day: 3, adjustment: .confirmed)]
        try await repository.save(regimen)
        let current = try await repository.syncSnapshot()
        let merged = try SyncSnapshot.merge(local: current, remote: previousEpoch, baseline: previousEpoch)
        let state = try #require(try merged.stashState())
        #expect(state.reconciliationFloor == fixture.date(2))
        #expect(state.lots.map(\.id) == [newLot.id])
        #expect(state.intakes.contains { $0.scheduledAt == fixture.date(3) && $0.isActive })
        #expect(StashAllocator().allocate(lots: state.lots, intakes: state.intakes).remaining[newLot.id] == 9.5)
        #expect(try SyncSnapshot.merge(local: merged, remote: previousEpoch, baseline: previousEpoch) == merged)
    }

    @Test func restoreFrontiersRemainMonotonicWithinOneResetEpoch() throws {
        var initial = StashState(reconciliationFloor: fixture.date(2), resetAt: fixture.date(2))
        var baseline = SyncSnapshot()
        try baseline.insertStash(initial)
        initial.reconciliationFloor = fixture.date(4)
        var remote = SyncSnapshot()
        try remote.insertStash(initial)
        let merged = try SyncSnapshot.merge(local: baseline, remote: remote, baseline: baseline)
        #expect(try merged.stashState()?.reconciliationFloor == fixture.date(4))
        #expect(try merged.stashState()?.resetAt == fixture.date(2))
    }

    @Test func postResetClockRollbackUsageSurvivesOfflineMergeAndQuiesces() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashEpoch-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = Mutex(StashTestSupport.date(0))
        let repository = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
        var regimen = try fixture.regimen(start: 0)
        regimen.injectionEvents = [fixture.event(regimen, day: 1.5)]
        try await repository.save(regimen)
        try await repository.saveStashLot(fixture.lot())
        let baseline = try await repository.syncSnapshot()
        clock.withLock { $0 = fixture.date(2) }
        try await repository.resetStash(at: fixture.date(2))
        clock.withLock { $0 = fixture.date(1) }
        let newLot = fixture.lot(opened: 1)
        try await repository.saveStashLot(newLot)
        clock.withLock { $0 = fixture.date(1.5) }
        regimen.injectionEvents[0].adjustment = .confirmed
        try await repository.save(regimen)
        let current = try await repository.syncSnapshot()
        var offline = baseline
        let staleFutureLot = fixture.lot(opened: 3)
        try offline.insert(staleFutureLot, key: "stashLot/\(staleFutureLot.id)")
        let merged = try SyncSnapshot.merge(local: current, remote: offline, baseline: baseline)
        let state = try #require(try merged.stashState())
        #expect(state.lots.map(\.id) == [newLot.id])
        #expect(state.intakes.contains { $0.isActive && $0.resetBoundary == state.resetAt })
        #expect(StashAllocator().allocate(lots: state.lots, intakes: state.intakes).remaining[newLot.id] == 9.5)
        #expect(try SyncSnapshot.merge(local: merged, remote: merged, baseline: merged) == merged)
    }
}
