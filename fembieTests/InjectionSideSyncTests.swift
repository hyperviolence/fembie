import Foundation
import Testing
@testable import fembie

struct InjectionSideSyncTests {
    private let fixture = InjectionSideTestSupport.self

    @Test(arguments: ["setting", "nested", "topLevel"])
    func sideMetadataRaisesFenceAndRejectsDownlevelSnapshots(kind: String) throws {
        var value = try fixture.regimen(side: kind == "setting" ? .left : nil)
        var event = kind == "topLevel"
            ? fixture.event(in: value, day: 8.5, side: .right) : value.injectionEvents[0]
        event.injectionSide = .right
        if kind == "nested" { value.injectionEvents[0] = event }
        var snapshot = SyncSnapshot()
        try snapshot.insert(value, key: "regimen/\(value.id)")
        if kind == "topLevel" { try snapshot.insert(event, key: "event/\(event.id)") }
        #expect(snapshot.version == 3)
        try snapshot.validate()
        snapshot.version = 2
        #expect(throws: SyncError.unsupportedVersion) { try snapshot.validate() }
    }

    @Test func fenceSurvivesDeletionResetRestartAndMerge() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-fence-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let value = try fixture.regimen()
        let repository = FileTrackingRepository(baseURL: directory)
        try await repository.save(value)
        #expect(try await repository.syncSnapshot().version == 3)
        try await repository.deleteRegimen(id: value.id)
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.syncSnapshot().version == 3)
        try await restarted.resetRegimenData()
        #expect(try await restarted.syncSnapshot().version == 3)
        let merged = try SyncSnapshot.merge(local: .init(), remote: .init(), baseline: .init(version: 3))
        #expect(merged.version == 3)
    }

    @Test func topLevelSaveAndReplacementRaiseStickyFence() async throws {
        for replace in [false, true] {
            let directory = URL.temporaryDirectory.appending(path: "sides-top-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let value = try fixture.regimen(side: nil)
            let event = fixture.event(in: value, day: 8.5, side: .left)
            let repository = FileTrackingRepository(baseURL: directory)
            if replace {
                try await repository.replaceTrackingData(regimens: [value], injectionEvents: [event], checkIns: [])
            } else {
                try await repository.save(value)
                try await repository.save(event)
            }
            #expect(try await repository.syncSnapshot().version == 3)
            try await repository.syncSnapshot().validate()
            try await repository.resetRegimenData()
            #expect(try await FileTrackingRepository(baseURL: directory).syncSnapshot().version == 3)
        }
    }

    @Test func applyAndMergePreserveNestedAndTopLevelSide() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-apply-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        var value = try fixture.regimen()
        value.injectionEvents[0].injectionSide = .right
        var remote = SyncSnapshot()
        try remote.insert(value, key: "regimen/\(value.id)")
        try remote.insert(value.injectionEvents[0], key: "event/\(value.injectionEvents[0].id)")
        let repository = FileTrackingRepository(baseURL: directory)
        _ = try await repository.applySyncSnapshot(remote, captured: .init())
        #expect(try await repository.regimens().first?.injectionEvents[0].injectionSide == .right)
        #expect(try await repository.injectionEvents().first?.injectionSide == .right)
        #expect(try await repository.syncSnapshot().version == 3)
        _ = try await repository.applySyncSnapshot(.init(version: 3), captured: remote)
        #expect(try await repository.regimens().isEmpty)
        #expect(try await repository.syncSnapshot().version == 3)
    }

    @Test func invalidOwnerAndUnknownSideAreRejected() throws {
        var value = try fixture.regimen(side: nil)
        value.route = .transdermal
        var event = value.injectionEvents[0]
        event.injectionSide = .left
        var snapshot = SyncSnapshot()
        try snapshot.insert(value, key: "regimen/\(value.id)")
        try snapshot.insert(event, key: "event/\(event.id)")
        #expect(throws: SyncError.invalidData) { try snapshot.validate() }
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        object["injectionSide"] = "middle"
        snapshot.records["event/\(event.id)"] = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try snapshot.validate() }
    }

    @Test func resetRecoversCorruptStoresWithoutLoweringFence() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-recovery-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        try await repository.save(fixture.regimen())
        try Data("corrupt".utf8).write(to: directory.appending(path: "regimens.json"))
        let restarted = FileTrackingRepository(baseURL: directory)
        try await restarted.resetRegimenData()
        #expect(try await restarted.regimens().isEmpty)
        #expect(try await restarted.syncSnapshot().version == 3)
    }
}
