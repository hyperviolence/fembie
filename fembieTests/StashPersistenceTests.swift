import Foundation
import Synchronization
import Testing

@testable import fembie

struct StashPersistenceTests {
    private let fixture = StashTestSupport.self

    @Test func repositorySettlesOldDoseBeforeScheduleEditAndRetainsDeletion() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashEdit-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = Mutex(StashTestSupport.date(0))
        let repository = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
        var regimen = try fixture.regimen(start: 0)
        try await repository.save(regimen)
        try await repository.saveStashLot(fixture.lot())
        clock.withLock { $0 = fixture.date(1) }
        regimen.doseMilligramsOfEster = 10
        try await repository.save(regimen)
        let edited = try await repository.stashState()
        #expect(edited.intakes.map(\.milligrams) == [5])
        clock.withLock { $0 = fixture.date(2) }
        try await repository.deleteRegimen(id: regimen.id)
        let deleted = try await repository.stashState()
        #expect(deleted.intakes.map(\.milligrams).sorted() == [5, 10])
        let restart = FileTrackingRepository(baseURL: url)
        #expect(try await restart.stashState() == deleted)
        #expect(try await restart.syncSnapshot().version == 4)
    }

    @Test func backupFiveRoundTripAndLegacyAbsencePreserveDifferentFromEmpty() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashBackup-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let repository = FileTrackingRepository(baseURL: url, clock: { StashTestSupport.date(0) })
        let lot = fixture.lot()
        try await repository.saveStashLot(lot)
        let backup = try await DataExporter(repository: repository).makeFile(exportedAt: fixture.date(0))
        let export = try DataImportValidator().decodeAndValidate(backup.data)
        #expect(export.formatVersion == 5)
        #expect(export.stash?.lots == [lot])
        let legacy = DataExport(formatVersion: 4, regimens: [], injectionEvents: [], checkIns: [])
        try await DataImporter(repository: repository).importData(JSONEncoder().encode(legacy))
        #expect(try await repository.stashState().lots == [lot])
        #expect(try await repository.stashState().reconciliationFloor != nil)
        #expect(
            try DataImportPreview(data: JSONEncoder().encode(legacy), fileName: "legacy").stashLotCount == nil
        )
        let empty = DataExport(regimens: [], injectionEvents: [], checkIns: [], stash: StashState())
        try await DataImporter(repository: repository).importData(JSONEncoder().encode(empty))
        #expect(try await repository.stashState().lots.isEmpty)
        #expect(
            try DataImportPreview(data: JSONEncoder().encode(empty), fileName: "empty").stashLotCount == 0)
    }

    @Test(arguments: [false, true]) func corruptTrackingStoresCanRestoreWhileStashExists(legacy: Bool)
        async throws {
        let url = URL.temporaryDirectory.appending(path: "StashRecovery-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let repository = FileTrackingRepository(baseURL: url, clock: { StashTestSupport.date(0) })
        try await repository.saveStashLot(fixture.lot())
        try Data("corrupt".utf8).write(to: url.appending(path: "regimens.json"))
        let fresh = FileTrackingRepository(baseURL: url, clock: { StashTestSupport.date(1) })
        let backup = DataExport(
            formatVersion: legacy ? 4 : 5, regimens: [], injectionEvents: [], checkIns: [])
        try await DataImporter(repository: fresh).importData(JSONEncoder().encode(backup))
        #expect(try await fresh.regimens().isEmpty)
        #expect(try await fresh.stashState().lots.count == (legacy ? 1 : 0))
    }

    @Test func failedLedgerWriteRollsBackTrackingBytesAndCaches() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashRollback-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let fail = Mutex(false)
        let repository = FileTrackingRepository(
            baseURL: url, clock: { StashTestSupport.date(0) },
            replacementWriter: { data, file in
                try data.write(to: file, options: .atomic)
                if file.lastPathComponent == "stash.json",
                    fail.withLock({ value in
                        let result = value
                        value = false
                        return result
                    }) {
                    throw CocoaError(.fileWriteUnknown)
                }
            })
        let regimen = try fixture.regimen(start: 0)
        try await repository.save(regimen)
        try await repository.saveStashLot(fixture.lot())
        let original = try await repository.stashState()
        let bytes = try Data(contentsOf: url.appending(path: "regimens.json"))
        fail.withLock { $0 = true }
        await #expect(throws: CocoaError.self) { try await repository.deleteRegimen(id: regimen.id) }
        #expect(try Data(contentsOf: url.appending(path: "regimens.json")) == bytes)
        #expect(try await repository.regimens().first?.id == regimen.id)
        #expect(try await repository.stashState() == original)
    }

    @Test func resetRegimenPreservesStockAndUsageButExplicitStashResetClears() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashReset-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = Mutex(StashTestSupport.date(0))
        let repository = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
        try await repository.save(fixture.regimen(start: 0))
        try await repository.saveStashLot(fixture.lot())
        clock.withLock { $0 = fixture.date(1) }
        try await repository.resetRegimenData()
        #expect(try await repository.stashState().lots.count == 1)
        #expect(try await repository.stashState().intakes.count == 1)
        try await repository.resetStash(at: fixture.date(1))
        #expect(try await repository.stashState().lots.isEmpty)
        #expect(try await repository.stashState().intakes.isEmpty)
        #expect(try await repository.syncSnapshot().version == 4)
    }

    @Test func stashCannotMasqueradeAsOldBackupAndMissingFiveIsRejected() throws {
        let export = DataExport(regimens: [], injectionEvents: [], checkIns: [])
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(export)) as? [String: Any])
        object["formatVersion"] = 4
        #expect(throws: DataImportError.invalidValue) {
            try DataImportValidator().decodeAndValidate(JSONSerialization.data(withJSONObject: object))
        }
        object["formatVersion"] = 5
        object["stash"] = nil
        #expect(throws: DataImportError.invalidValue) {
            try DataImportValidator().decodeAndValidate(JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test func fullValidatedBackupRecoversCorruptStashButLegacyCannotEraseIt() async throws {
        let url = URL.temporaryDirectory.appending(path: "StashCorrupt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let corrupt = Data("corrupt Stash bytes".utf8)
        try corrupt.write(to: url.appending(path: "stash.json"))
        let repository = FileTrackingRepository(baseURL: url)
        let legacy = DataExport(formatVersion: 4, regimens: [], injectionEvents: [], checkIns: [])
        await #expect(throws: (any Error).self) {
            try await DataImporter(repository: repository).importData(JSONEncoder().encode(legacy))
        }
        #expect(try Data(contentsOf: url.appending(path: "stash.json")) == corrupt)
        let state = StashState(lots: [fixture.lot()])
        let full = DataExport(regimens: [], injectionEvents: [], checkIns: [], stash: state)
        try await DataImporter(repository: repository).importData(JSONEncoder().encode(full))
        #expect(try await repository.stashState() == state)
    }

}
