import Foundation
import Testing
@testable import fembie

struct InjectionSidePersistenceTests {
    private let fixture = InjectionSideTestSupport.self

    @Test func diskBackupAndImportPreserveExactSidesAndDates() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-roundtrip-\(UUID())")
        let restoredDirectory = URL.temporaryDirectory.appending(path: "sides-restored-\(UUID())")
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: restoredDirectory)
        }
        var value = try fixture.regimen(side: .right)
        value.injectionEvents[0].injectionSide = .right
        value.injectionEvents[0].adjustment = .moved(actualAt: fixture.start.addingTimeInterval(0.123456))
        let repository = FileTrackingRepository(baseURL: directory)
        try await repository.save(value)
        try await repository.save(value.injectionEvents[0])
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.regimens().first?.injectionEvents.first?.injectionSide == .right)
        #expect(try await restarted.injectionEvents().first?.injectionSide == .right)
        let backup = try await DataExporter(repository: restarted).makeFile()
        let decoded = try DataImportValidator().decodeAndValidate(backup.data)
        #expect(decoded.formatVersion == 5)
        #expect(decoded.regimens.first?.firstInjectionSide == .right)
        #expect(decoded.regimens.first?.effectiveFrom == value.effectiveFrom)
        #expect(decoded.regimens.first?.injectionEvents.first?.adjustment == value.injectionEvents[0].adjustment)
        let destination = FileTrackingRepository(baseURL: restoredDirectory)
        try await DataImporter(repository: destination).importData(backup.data)
        #expect(try await destination.regimens().first?.injectionEvents.first?.id == value.injectionEvents[0].id)
        #expect(try await destination.syncSnapshot().version == 4)
    }

    @Test(arguments: [1, 2, 3])
    func legacyBackupsRemainDefaultOff(version: Int) throws {
        let value = try fixture.regimen(side: nil)
        let export = DataExport(formatVersion: version, regimens: [value], injectionEvents: [], checkIns: [])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = version >= 3 ? .deferredToDate : .iso8601
        let decoded = try DataImportValidator().decodeAndValidate(encoder.encode(export))
        #expect(decoded.regimens.first?.firstInjectionSide == nil)
        #expect(decoded.regimens.first?.injectionEvents.allSatisfy { $0.injectionSide == nil } == true)
    }

    @Test func sideMetadataCannotMasqueradeAsLegacyVersion() throws {
        let value = try fixture.regimen()
        let export = DataExport(formatVersion: 1, regimens: [value], injectionEvents: [], checkIns: [])
        #expect(export.formatVersion == 4)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(export)) as? [String: Any])
        object["formatVersion"] = 3
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DataImportError.invalidValue) { try DataImportValidator().decodeAndValidate(data) }
    }

    @Test func backupRejectsMismatchedNestedAndTopLevelSides() throws {
        var value = try fixture.regimen()
        value.injectionEvents[0].injectionSide = .left
        var event = value.injectionEvents[0]
        event.injectionSide = .right
        let export = DataExport(regimens: [value], injectionEvents: [event], checkIns: [])
        let data = try JSONEncoder().encode(export)
        #expect(throws: DataImportError.inconsistentInjectionEvent) {
            try DataImportValidator().decodeAndValidate(data)
        }
    }

    @Test func topLevelSideRequiresEligibleOwnerAcrossImportSaveAndReplace() async throws {
        var value = try fixture.regimen(side: nil)
        value.route = .transdermal
        var event = value.injectionEvents[0]
        event.injectionSide = .left
        let export = DataExport(regimens: [value], injectionEvents: [event], checkIns: [])
        let data = try JSONEncoder().encode(export)
        #expect(throws: DataImportError.invalidValue) { try DataImportValidator().decodeAndValidate(data) }
        let directory = URL.temporaryDirectory.appending(path: "sides-ineligible-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        try await repository.save(value)
        await #expect(throws: (any Error).self) { try await repository.save(event) }
        await #expect(throws: (any Error).self) {
            try await repository.replaceTrackingData(regimens: [value], injectionEvents: [event], checkIns: [])
        }
    }

    @Test func failedImportPreservesMetadataAndStickyFence() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-failed-import-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        var original = try fixture.regimen()
        original.injectionEvents[0].injectionSide = .left
        let repository = FileTrackingRepository(baseURL: directory)
        try await repository.save(original)
        let failing = FileTrackingRepository(baseURL: directory, replacementWriter: { _, _ in
            throw CocoaError(.fileWriteUnknown)
        })
        await #expect(throws: (any Error).self) {
            try await failing.replaceTrackingData(regimens: [], injectionEvents: [], checkIns: [])
        }
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.regimens().first?.injectionEvents[0].injectionSide == .left)
        #expect(try await restarted.syncSnapshot().version == 3)
    }
}
