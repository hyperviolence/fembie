import Foundation
import Synchronization
import Testing
@testable import fembie

struct TrackingDataRecoveryTests {
    private let stores = ["regimens.json", "injectionEvents.json", "checkIns.json"]

    private func directory() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "TrackingRecovery-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func backup(empty: Bool = false, version: Int = 3, progesterone: Bool = false) throws -> DataExport {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let regimen = try Regimen(
            id: UUID(), ester: progesterone ? RegimenSubstance.progesteroneFormulation : "EEn",
            doseMilligramsOfEster: progesterone ? 100 : 4, route: progesterone ? .oral : .intramuscular,
            intervalHours: 168, effectiveFrom: date, effectiveUntil: nil, timeZoneIdentifier: "UTC",
            substance: progesterone ? .progesterone : nil
        )
        let event = InjectionEvent(id: UUID(), regimenID: regimen.id, scheduledAt: date, doseMilligramsOfEster: 4)
        let checkIn = CheckIn(id: UUID(), recordedAt: date, mood: 5, libido: 6, energy: 7)
        return DataExport(formatVersion: version, regimens: empty ? [] : [regimen],
                          injectionEvents: empty ? [] : [event], checkIns: empty ? [] : [checkIn])
    }

    private func encoded(_ backup: DataExport) throws -> Data {
        let encoder = JSONEncoder()
        if backup.formatVersion < 3 { encoder.dateEncodingStrategy = .iso8601 }
        return try encoder.encode(backup)
    }

    private func expectValues(_ expected: DataExport, in repository: FileTrackingRepository) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(await repository.regimens()) == encoder.encode(expected.regimens))
        #expect(try encoder.encode(await repository.injectionEvents()) == encoder.encode(expected.injectionEvents))
        #expect(try encoder.encode(await repository.checkIns()) == encoder.encode(expected.checkIns))
    }

    @Test(arguments: ["regimens.json", "injectionEvents.json", "checkIns.json"], [false, true])
    func validBackupRecoversCorruptStore(store: String, cached: Bool) async throws {
        for version in 1...3 {
            for empty in [false, true] {
                let url = try directory()
                defer { try? FileManager.default.removeItem(at: url) }
                let repository = FileTrackingRepository(baseURL: url)
                if cached {
                    let old = try backup()
                    try await repository.replaceTrackingData(regimens: old.regimens,
                        injectionEvents: old.injectionEvents, checkIns: old.checkIns)
                }
                try Data("broken JSON\n\u{0}".utf8).write(to: url.appending(path: store))
                let labs = Data("untouched labs".utf8)
                try labs.write(to: url.appending(path: "labResults.json"))
                let expected = try backup(empty: empty, version: version)
                try await DataImporter(repository: repository).importData(encoded(expected))
                try await expectValues(expected, in: repository)
                try await expectValues(expected, in: FileTrackingRepository(baseURL: url))
                #expect(try Data(contentsOf: url.appending(path: "labResults.json")) == labs)
                try expectNoRecoveryCopies(in: url)
            }
        }
    }

    @Test(arguments: [1, 2, 3], [false, true])
    func failedReplacementRestoresExactBytesPresenceAndCache(failure: Int, cached: Bool) async throws {
        for missing in [false, true] {
            let url = try directory()
            defer { try? FileManager.default.removeItem(at: url) }
            let writes = Mutex(0)
            let repository = FileTrackingRepository(baseURL: url, replacementWriter: { data, file in
                let number = writes.withLock { count in count += 1; return count }
                try data.write(to: file, options: .atomic)
                if number == failure { throw CocoaError(.fileWriteUnknown) }
            })
            let old = try backup()
            if cached {
                // Seed through save so the injected transaction writer is reserved for the import.
                for value in old.regimens { try await repository.save(value) }
                for value in old.injectionEvents { try await repository.save(value) }
                for value in old.checkIns { try await repository.save(value) }
            }
            let corrupt = Data(" old corrupt bytes \n\u{0}".utf8)
            try seedOriginalFiles(at: url, bytes: missing ? nil : corrupt)
            await #expect(throws: CocoaError.self) {
                try await DataImporter(repository: repository).importData(encoded(backup()))
            }
            for store in stores {
                let file = url.appending(path: store)
                if missing { #expect(!FileManager.default.fileExists(atPath: file.path())) } else {
                    #expect(try Data(contentsOf: file) == corrupt)
                }
            }
            try expectNoRecoveryCopies(in: url)
            if cached { try await expectValues(old, in: repository) }
            let expected = try backup()
            try await DataImporter(repository: repository).importData(encoded(expected))
            try await expectValues(expected, in: repository)
            try await expectValues(expected, in: FileTrackingRepository(baseURL: url))
        }
    }

    private func expectNoRecoveryCopies(in url: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        #expect(!files.contains { $0.lastPathComponent.hasPrefix(".restore-") })
    }

    private func seedOriginalFiles(at url: URL, bytes: Data?) throws {
        for store in stores {
            let file = url.appending(path: store)
            if let bytes {
                try bytes.write(to: file)
            } else if FileManager.default.fileExists(atPath: file.path()) {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    @Test func invalidBackupAndUnreadableOldStoreDoNotWrite() async throws {
        let url = try directory()
        defer { try? FileManager.default.removeItem(at: url) }
        let writes = Mutex(0)
        let repository = FileTrackingRepository(baseURL: url, replacementWriter: { _, _ in
            writes.withLock { $0 += 1 }
        })
        let corrupt = Data("invalid local JSON".utf8)
        try corrupt.write(to: url.appending(path: "regimens.json"))
        await #expect(throws: (any Error).self) {
            try await DataImporter(repository: repository).importData(Data("{}".utf8))
        }
        #expect(try Data(contentsOf: url.appending(path: "regimens.json")) == corrupt)
        // A directory is an I/O failure, not recoverable JSON corruption.
        try FileManager.default.createDirectory(
            at: url.appending(path: "checkIns.json"), withIntermediateDirectories: true
        )
        await #expect(throws: (any Error).self) {
            try await DataImporter(repository: repository).importData(encoded(backup(progesterone: true)))
        }
        #expect(writes.withLock { $0 } == 0)
        #expect(!FileManager.default.fileExists(atPath: url.appending(path: "syncVersion.json").path()))
        #expect(try Data(contentsOf: url.appending(path: "regimens.json")) == corrupt)
    }

    @Test func failedRollbackRetainsOriginalBytesAndReportsBothFailures() async throws {
        let url = try directory()
        defer { try? FileManager.default.removeItem(at: url) }
        let corrupt = Data("original corrupt bytes".utf8)
        for store in stores { try corrupt.write(to: url.appending(path: store)) }
        let writes = Mutex(0)
        let repository = FileTrackingRepository(baseURL: url, replacementWriter: { data, file in
            let number = writes.withLock { count in count += 1; return count }
            if number == 2 || number == 3 { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: file, options: .atomic)
        })
        do {
            try await DataImporter(repository: repository).importData(encoded(backup()))
            Issue.record("Expected replacement and rollback failures")
        } catch let error as TrackingDataReplacementError {
            #expect(error.original is CocoaError)
            #expect(error.rollbackErrors.count == 1)
            for store in stores {
                #expect(try Data(contentsOf: error.recoveryURL.appending(path: store)) == corrupt)
            }
            #expect(try Data(contentsOf: url.appending(path: "regimens.json")) == corrupt)
        }
    }

    @Test func progesteroneFenceIsRaisedAndNeverDowngradedByRestore() async throws {
        let url = try directory()
        defer { try? FileManager.default.removeItem(at: url) }
        let repository = FileTrackingRepository(baseURL: url)
        try Data("broken JSON".utf8).write(to: url.appending(path: "regimens.json"))
        let incoming = try backup(progesterone: true)
        try await DataImporter(repository: repository).importData(encoded(incoming))
        #expect(try await repository.syncSnapshot().version == 2)
        try await DataImporter(repository: repository).importData(encoded(backup(empty: true)))
        #expect(try await FileTrackingRepository(baseURL: url).syncSnapshot().version == 2)
    }
}
