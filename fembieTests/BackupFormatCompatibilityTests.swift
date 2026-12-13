import Foundation
import Testing
@testable import fembie

@MainActor
struct BackupFormatCompatibilityTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test(arguments: [1, 2])
    func ordinaryLegacyBackupsRemainReadable(version: Int) throws {
        let value = try regimen(progesterone: version == 2)
        let data = try legacyData(regimen: value, version: version)
        let decoded = try DataImportValidator().decodeAndValidate(data)
        #expect(decoded.formatVersion == version)
        #expect(decoded.regimens.first?.effectiveFrom == start)
        #expect(decoded.regimens.first?.treatment == value.treatment)
    }

    @Test func lossyLegacyScheduleIsRejectedBeforeReplacingDestination() async throws {
        var value = try regimen()
        value.intervalHours = 1.234 * 24
        value = try InjectionSchedule().extending(value, through: start.addingTimeInterval(10 * 86_400))
        let data = try legacyData(regimen: value, version: 1)
        let original = try regimen()
        let destination = TestTrackingRepository(regimens: [original])

        await #expect(throws: DataImportError.invalidValue) {
            try await DataImporter(repository: destination).importData(data)
        }

        let retained = try await destination.regimens()
        #expect(retained.map(\.id) == [original.id])
    }

    @Test func legacyConfirmedDateRepairRemainsAvailableDuringActualLoad() async throws {
        var value = try InjectionSchedule().extending(regimen(), through: start.addingTimeInterval(14 * 86_400))
        let old = try #require(value.injectionEvents.first)
        value.injectionEvents[0] = InjectionEvent(id: old.id, regimenID: value.id,
            scheduledAt: old.scheduledAt.addingTimeInterval(60), doseMilligramsOfEster: 4, adjustment: .confirmed)
        let data = try legacyData(regimen: value, version: 1)
        let destination = TestTrackingRepository()
        try await DataImporter(repository: destination).importData(data)
        let imported = try #require(await destination.regimens().first)
        // Preflight must not persist a generated or repaired copy.
        #expect(imported.injectionEvents.first?.scheduledAt == old.scheduledAt.addingTimeInterval(60))
        let model = RegimenViewModel(repository: destination, clock: { self.start })
        await model.load()
        #expect(model.hasLoaded)
        let repaired = try #require(model.regimens.first?.injectionEvents.first)
        #expect(repaired.id == old.id)
        #expect(repaired.scheduledAt == start)
        #expect(repaired.adjustment == .moved(actualAt: start.addingTimeInterval(60)))
    }

    @Test func standaloneLegacyDatesDoNotNeedToMatchRecurringSlots() throws {
        var value = try regimen()
        value.individualDoseOnly = true
        value.injectionEvents = [InjectionEvent(id: UUID(), regimenID: value.id,
            scheduledAt: start.addingTimeInterval(123), doseMilligramsOfEster: 4, isIndividual: true)]
        let decoded = try DataImportValidator().decodeAndValidate(legacyData(regimen: value, version: 1))
        #expect(decoded.regimens.first?.injectionEvents.first?.scheduledAt == start.addingTimeInterval(123))
    }

    @Test(arguments: ["true", "3.5", "\"3\""])
    func malformedVersionMetadataIsRejected(version: String) throws {
        let data = Data("{\"formatVersion\":\(version),\"regimens\":[],\"injectionEvents\":[],\"checkIns\":[]}".utf8)
        #expect(throws: DataImportError.invalidJSON) { try DataImportValidator().decodeAndValidate(data) }
    }

    @Test(arguments: [1, 2, 3])
    func versionCannotMislabelItsDateRepresentation(version: Int) throws {
        let dateValue = version == 3 ? "\"2023-11-14T22:13:20Z\"" : "721692800.25"
        let data = Data("""
        {"formatVersion":\(version),"regimens":[],"injectionEvents":[],"checkIns":[{
          "id":"00000000-0000-0000-0000-000000000001","recordedAt":\(dateValue),"mood":5,"libido":5,"energy":5}]}
        """.utf8)
        #expect(throws: DataImportError.invalidJSON) { try DataImportValidator().decodeAndValidate(data) }
    }

    private func regimen(progesterone: Bool = false) throws -> Regimen {
        try Regimen(id: UUID(),
            ester: progesterone ? RegimenSubstance.progesteroneFormulation : "Estradiol Enanthate (EEn)",
            doseMilligramsOfEster: progesterone ? 100 : 4, route: progesterone ? .oral : .intramuscular,
            intervalHours: 168, effectiveFrom: start, effectiveUntil: nil, timeZoneIdentifier: "UTC",
            substance: progesterone ? .progesterone : nil)
    }

    private func legacyData(regimen: Regimen, version: Int) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(DataExport(formatVersion: version, regimens: [regimen],
                                             injectionEvents: [], checkIns: []))
    }
}
