import Foundation
import Testing
@testable import fembie

struct InjectionSideSyncConflictTests {
    @Test func concurrentRegimenEditAndSideCorrectionKeepDuplicateCopiesConsistent() async throws {
        var owner = try InjectionSideTestSupport.regimen()
        owner.injectionEvents[0].adjustment = .confirmed
        owner.injectionEvents[0].injectionSide = .left
        var baseline = SyncSnapshot()
        try baseline.insert(owner, key: "regimen/\(owner.id)")
        try baseline.insert(owner.injectionEvents[0], key: "event/\(owner.injectionEvents[0].id)")
        var local = baseline
        var corrected = owner
        let original = owner.injectionEvents[0]
        let actualAt = original.scheduledAt.addingTimeInterval(60)
        corrected.injectionEvents[0] = InjectionEvent(id: original.id, regimenID: owner.id,
            scheduledAt: original.scheduledAt, doseMilligramsOfEster: 3,
            adjustment: .moved(actualAt: actualAt), injectionSide: .right)
        try local.insert(corrected, key: "regimen/\(owner.id)")
        try local.insert(corrected.injectionEvents[0], key: "event/\(owner.injectionEvents[0].id)")
        let unmatched = InjectionSideTestSupport.event(in: owner, day: 8.5, side: .right)
        try local.insert(unmatched, key: "event/\(unmatched.id)")
        var remote = baseline
        owner.color = .blue
        try remote.insert(owner, key: "regimen/\(owner.id)")

        let merged = try SyncSnapshot.merge(local: local, remote: remote, baseline: baseline)
        try merged.validate()
        #expect(merged.version == 3)
        #expect(try merged.values(Regimen.self, prefix: "regimen/").first?.color == .blue)
        let mergedOwner = try #require(try merged.values(Regimen.self, prefix: "regimen/").first)
        #expect(mergedOwner.injectionEvents[0] == corrected.injectionEvents[0])
        #expect(mergedOwner.injectionEvents.count == owner.injectionEvents.count)
        #expect(!mergedOwner.injectionEvents.contains { $0.id == unmatched.id })
        let mergedEvents = try merged.values(InjectionEvent.self, prefix: "event/")
        #expect(mergedEvents.first(where: { $0.id == original.id }) == corrected.injectionEvents[0])
        #expect(mergedEvents.first(where: { $0.id == unmatched.id }) == unmatched)
        let directory = URL.temporaryDirectory.appending(path: "sides-sync-conflict-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        _ = try await repository.applySyncSnapshot(merged, captured: .init())
        let backup = try await DataExporter(repository: repository).makeFile()
        let decoded = try DataImportValidator().decodeAndValidate(backup.data)
        #expect(decoded.regimens.first?.injectionEvents[0].injectionSide == .right)
        #expect(decoded.injectionEvents.first(where: { $0.id == original.id }) == corrected.injectionEvents[0])
    }

    @Test func inconsistentSideBearingDuplicateSnapshotIsRejectedBeforeApply() async throws {
        var owner = try InjectionSideTestSupport.regimen()
        owner.injectionEvents[0].injectionSide = .left
        var event = owner.injectionEvents[0]
        event.injectionSide = .right
        var snapshot = SyncSnapshot()
        try snapshot.insert(owner, key: "regimen/\(owner.id)")
        try snapshot.insert(event, key: "event/\(event.id)")
        #expect(throws: SyncError.invalidData) { try snapshot.validate() }
        let directory = URL.temporaryDirectory.appending(path: "sides-inconsistent-replace-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        await #expect(throws: SyncError.invalidData) {
            try await repository.replaceTrackingData(regimens: [owner], injectionEvents: [event], checkIns: [])
        }
    }

    @Test func duplicateEventCannotChangeRegimenOwnerDuringMerge() throws {
        var first = try InjectionSideTestSupport.regimen()
        let second = try InjectionSideTestSupport.regimen()
        first.injectionEvents[0].injectionSide = .left
        let nested = first.injectionEvents[0]
        let wrongOwner = InjectionEvent(id: nested.id, regimenID: second.id, scheduledAt: nested.scheduledAt,
                                       doseMilligramsOfEster: 4, injectionSide: .left)
        var snapshot = SyncSnapshot()
        try snapshot.insert(first, key: "regimen/\(first.id)")
        try snapshot.insert(second, key: "regimen/\(second.id)")
        try snapshot.insert(wrongOwner, key: "event/\(wrongOwner.id)")
        #expect(throws: SyncError.invalidData) { try snapshot.validate() }
        #expect(throws: SyncError.invalidData) {
            try SyncSnapshot.merge(local: snapshot, remote: .init(), baseline: .init())
        }
    }

}
