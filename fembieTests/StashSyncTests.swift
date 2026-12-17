import Foundation
import Testing

@testable import fembie

struct StashSyncTests {
    private let fixture = StashTestSupport.self

    @Test func differentOfflineIntakesUnionAndDuplicateIntakeConverges() throws {
        let regimen = try fixture.regimen(start: 0)
        let initial = StashState(lots: [fixture.lot()])
        let opened = try StashLedger().reconciling(
            initial, regimens: [regimen], events: [], now: fixture.date(0))
        let one = try StashLedger().reconciling(opened, regimens: [regimen], events: [], now: fixture.date(1))
        let two = try StashLedger().reconciling(opened, regimens: [regimen], events: [], now: fixture.date(2))
        var baseline = SyncSnapshot()
        var local = SyncSnapshot()
        var remote = SyncSnapshot()
        try baseline.insertStash(opened)
        try local.insertStash(one)
        try remote.insertStash(two)
        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: baseline)
        try merged.validate()
        let state = try #require(try merged.stashState())
        #expect(state.intakes.count == 2)
        #expect(
            StashAllocator().allocate(lots: state.lots, intakes: state.intakes).remaining.values.first == 9)
        #expect(try SyncSnapshot.merge(local: merged, remote: merged, baseline: merged) == merged)
    }

    @Test func sameRecordCorrectionUsesRemoteWinnerAndKeepsTombstone() throws {
        let regimen = try fixture.regimen(start: 0)
        var state = try StashLedger().reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [], now: fixture.date(1))
        var baseline = SyncSnapshot()
        try baseline.insertStash(state)
        var local = baseline
        state.intakes[0].isActive = false
        state.intakes[0].lastAdjustment = .skipped
        var remote = SyncSnapshot()
        try remote.insertStash(state)
        var localState = try #require(try local.stashState())
        localState.intakes[0].lastAdjustment = .confirmed
        try local.insertStash(localState)
        let result = try SyncSnapshot.merge(local: local, remote: remote, baseline: baseline)
        #expect(try result.stashState()?.intakes.first?.isActive == false)
    }

    @Test func duplicateAliasesAndVersionDowngradeAreRejected() throws {
        let regimen = try fixture.regimen(start: 0)
        var state = try StashLedger().reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [], now: fixture.date(1))
        var duplicate = try #require(state.intakes.first)
        duplicate.id = "individual/\(try #require(duplicate.eventAliases.first))"
        state.intakes.append(duplicate)
        #expect(throws: StashError.self) { try state.validate() }
        state.intakes.removeLast()
        var snapshot = SyncSnapshot()
        try snapshot.insertStash(state)
        snapshot.version = 3
        #expect(throws: SyncError.unsupportedVersion) { try snapshot.validate() }
    }

    @Test func aliasesUnionWithoutOverwritingRemoteSkipAndEncodingQuiesces() throws {
        let regimen = try fixture.regimen(start: 0)
        let initial = try StashLedger().reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [], now: fixture.date(1))
        var baseline = SyncSnapshot()
        try baseline.insertStash(initial)
        var first = initial
        var second = initial
        let firstAlias = UUID()
        let secondAlias = UUID()
        first.intakes[0].eventAliases.insert(firstAlias)
        second.intakes[0].eventAliases.insert(secondAlias)
        second.intakes[0].isActive = false
        second.intakes[0].lastAdjustment = .skipped
        var local = SyncSnapshot()
        var remote = SyncSnapshot()
        try local.insertStash(first)
        try remote.insertStash(second)
        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: baseline)
        let state = try #require(try merged.stashState())
        #expect(state.intakes[0].eventAliases.contains(firstAlias))
        #expect(state.intakes[0].eventAliases.contains(secondAlias))
        #expect(!state.intakes[0].isActive)
        var encoded = merged
        for _ in 0..<20 {
            let decoded = try JSONDecoder().decode(SyncSnapshot.self, from: JSONEncoder().encode(encoded))
            var next = SyncSnapshot()
            try next.insertStash(try #require(try decoded.stashState()))
            #expect(next.records == encoded.records)
            encoded = next
        }
    }

    @Test func closedBindingCannotBeReopenedByOfflineFrontierRefresh() throws {
        let regimen = try fixture.regimen(start: 0)
        var state = try StashLedger().reconciling(
            StashState(lots: [fixture.lot()]),
            regimens: [regimen], events: [], now: fixture.date(0))
        var baseline = SyncSnapshot()
        try baseline.insertStash(state)
        var remote = SyncSnapshot()
        state.bindings[0].reconciledThrough = fixture.date(2)
        try remote.insertStash(state)
        state.bindings[0].closedAt = fixture.date(1)
        var local = SyncSnapshot()
        try local.insertStash(state)
        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: baseline)
        #expect(try merged.stashState()?.bindings[0].closedAt == fixture.date(1))
        #expect(try merged.stashState()?.bindings[0].reconciledThrough == fixture.date(2))
    }

}
