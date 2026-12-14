import Foundation
import Testing
@testable import fembie

@MainActor
struct DataImportPreviewTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private let empty = Data(#"{"formatVersion":3,"regimens":[],"injectionEvents":[],"checkIns":[]}"#.utf8)

    @Test func emptyPreviewHasFilenameAndExplicitZeroCountsWithoutWrites() async throws {
        let repository = TestTrackingRepository()
        let model = DataExportViewModel(repository: repository)

        try model.prepareImport(empty, fileName: "empty backup.json")
        let preview = try #require(model.pendingImport)

        #expect(preview.fileName == "empty backup.json")
        #expect(preview.regimenCount == 0)
        #expect(preview.injectionRecordCount == 0)
        #expect(preview.checkInCount == 0)
        #expect(await repository.replacementCalls == 0)
        #expect(model.importRevision == 0)
        #expect(!model.isImporting)
    }

    @Test(arguments: [1, 2, 3])
    func countsUniqueRecordsAcrossNestedAndTopLevelEvents(version: Int) throws {
        var recurring = try regimen()
        var shared = event(regimenID: recurring.id)
        shared.adjustment = .skipped
        let nestedOnly = event(regimenID: recurring.id, offset: 604_800)
        recurring.injectionEvents = [shared, nestedOnly]
        var standalone = try regimen(progesterone: version >= 2)
        standalone.individualDoseOnly = true
        var individual = event(regimenID: standalone.id)
        individual.isIndividual = true
        individual.adjustment = .confirmed
        standalone.injectionEvents = [individual]
        let topLevelOnly = event(regimenID: recurring.id, offset: 1_209_600)
        let export = DataExport(formatVersion: version, regimens: [recurring, standalone],
                                injectionEvents: [shared, topLevelOnly, individual],
                                checkIns: [CheckIn(id: UUID(), recordedAt: date, mood: 5, libido: 4, energy: 3)])

        let preview = try DataImportPreview(data: encode(export), fileName: "mixed.json")

        #expect(preview.regimenCount == 2)
        #expect(preview.injectionRecordCount == 4)
        #expect(preview.checkInCount == 1)
    }

    @Test func legacySingularAndNestedOnlyRecordsAreCounted() throws {
        var value = try regimen()
        value.injectionEvents = [event(regimenID: value.id)]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try JSONSerialization.jsonObject(with: encoder.encode(value))
        let data = try JSONSerialization.data(withJSONObject: [
            "regimen": object, "injectionEvents": [], "checkIns": []
        ])

        let preview = try DataImportPreview(data: data, fileName: "legacy.json")

        #expect(preview.regimenCount == 1)
        #expect(preview.injectionRecordCount == 1)
    }

    @Test func cancelAndStaleConfirmationDoNotWrite() async throws {
        let repository = TestTrackingRepository()
        let model = DataExportViewModel(repository: repository)
        try model.prepareImport(empty, fileName: "first.json")
        let oldID = try #require(model.pendingImport?.id)
        model.cancelImport()
        #expect(model.pendingImport == nil)
        await #expect(throws: CancellationError.self) { try await model.confirmImport(id: oldID) }
        try model.prepareImport(empty, fileName: "second.json")
        await #expect(throws: CancellationError.self) { try await model.confirmImport(id: oldID) }
        #expect(model.pendingImport?.fileName == "second.json")
        model.cancelImport()
        #expect(model.pendingImport == nil)
        #expect(await repository.replacementCalls == 0)
        #expect(model.importRevision == 0)
    }

    @Test func invalidPreparationClearsPreviousPreviewAndNeverWrites() async throws {
        let repository = TestTrackingRepository()
        let model = DataExportViewModel(repository: repository)
        let invalid = [
            Data("not JSON".utf8),
            Data(#"{"formatVersion":5,"regimens":[],"injectionEvents":[],"checkIns":[]}"#.utf8),
            Data(#"{"formatVersion":3,"regimens":[],"injectionEvents":[],"checkIns":[],"extra":true}"#.utf8),
            Data("""
            {"regimens":[],"injectionEvents":[],"checkIns":[{
            "id":"00000000-0000-0000-0000-000000000001","recordedAt":"2023-11-14T22:13:20Z",
            "mood":99,"libido":5,"energy":5}]}
            """.utf8),
            Data(repeating: 32, count: DataImportValidator.maximumFileSize + 1)
        ]
        for data in invalid {
            try model.prepareImport(empty, fileName: "valid.json")
            #expect(throws: DataImportError.self) { try model.prepareImport(data, fileName: "invalid.json") }
            #expect(model.pendingImport == nil)
        }
        #expect(await repository.replacementCalls == 0)
        #expect(model.importRevision == 0)
    }

    @Test func confirmationImportsSnapshotOnceAndUpdatesRevision() async throws {
        let source = TestTrackingRepository(regimens: [try regimen()])
        let file = try await DataExporter(repository: source).makeFile()
        var selected = file.data
        let destination = TestTrackingRepository()
        let model = DataExportViewModel(repository: destination)
        try model.prepareImport(selected, fileName: "selected.json")
        let preview = try #require(model.pendingImport)
        selected = empty
        #expect(preview.data == file.data)
        #expect(preview.data != selected)

        try await model.confirmImport(id: preview.id)

        #expect(model.pendingImport == nil)
        #expect(!model.isImporting)
        #expect(model.importRevision == 1)
        #expect(await destination.replacementCalls == 1)
        #expect(try await destination.regimens().map(\.id) == source.regimens().map(\.id))
        await #expect(throws: CancellationError.self) { try await model.confirmImport(id: preview.id) }
        #expect(await destination.replacementCalls == 1)
    }

    @Test func mappedFileChangesDoNotAlterStagedBytes() async throws {
        let directory = URL.temporaryDirectory.appending(path: "preview-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "selected.json")
        let data = try encode(DataExport(regimens: [try regimen()], injectionEvents: [], checkIns: []))
        try data.write(to: url)
        let mapped = try Data(contentsOf: url, options: .alwaysMapped)
        let repository = TestTrackingRepository()
        let model = DataExportViewModel(repository: repository)
        try model.prepareImport(mapped, fileName: url.lastPathComponent)
        let preview = try #require(model.pendingImport)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data(repeating: 32, count: data.count))
        try handle.close()

        #expect(preview.data == data)
        try await model.confirmImport(id: preview.id)
        #expect(try await repository.regimens().count == 1)
        #expect(model.importRevision == 1)
    }

    @Test func replacementFailureConsumesPreviewWithoutRevision() async throws {
        let repository = TestTrackingRepository(regimens: [try regimen()])
        await repository.configure(failWrites: true)
        let model = DataExportViewModel(repository: repository)
        try model.prepareImport(empty, fileName: "empty.json")
        let id = try #require(model.pendingImport?.id)

        await #expect(throws: CocoaError.self) { try await model.confirmImport(id: id) }

        #expect(model.pendingImport == nil)
        #expect(!model.isImporting)
        #expect(model.importRevision == 0)
        #expect(await repository.replacementCalls == 1)
        #expect(try await repository.regimens().count == 1)
    }

    @Test func concurrentConfirmAndPreparationCannotReplaceTwice() async throws {
        let repository = TestTrackingRepository()
        await repository.configure(writeDelay: .seconds(60))
        let model = DataExportViewModel(repository: repository)
        try model.prepareImport(empty, fileName: "empty.json")
        let id = try #require(model.pendingImport?.id)
        let first = Task { try await model.confirmImport(id: id) }
        while !model.isImporting { await Task.yield() }

        await #expect(throws: CancellationError.self) { try await model.confirmImport(id: id) }
        #expect(throws: CancellationError.self) { try model.prepareImport(empty, fileName: "other.json") }
        model.cancelImport()
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }

        #expect(model.pendingImport == nil)
        #expect(model.importRevision == 0)
        #expect(await repository.replacementCalls == 1)
    }

    private func regimen(progesterone: Bool = false) throws -> Regimen {
        try Regimen(id: UUID(),
                    ester: progesterone ? RegimenSubstance.progesteroneFormulation : "Estradiol Enanthate (EEn)",
                    doseMilligramsOfEster: progesterone ? 100 : 4, route: progesterone ? .oral : .intramuscular,
                    intervalHours: 168, effectiveFrom: date, effectiveUntil: nil, timeZoneIdentifier: "UTC",
                    substance: progesterone ? .progesterone : nil)
    }

    private func event(regimenID: UUID, offset: TimeInterval = 0) -> InjectionEvent {
        InjectionEvent(id: UUID(), regimenID: regimenID, scheduledAt: date.addingTimeInterval(offset),
                       doseMilligramsOfEster: 4, adjustment: .none)
    }

    private func encode(_ export: DataExport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = export.formatVersion >= 3 ? .deferredToDate : .iso8601
        return try encoder.encode(export)
    }
}
