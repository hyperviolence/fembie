import Foundation
import Testing
@testable import fembie

@MainActor
struct BackupTimestampRoundTripTests {
    @Test func fractionalIntervalSelfBackupLoadsWithoutScheduleRepair() async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let horizon = start.addingTimeInterval(10 * 86_400)
        let original = try InjectionSchedule().extending(
            Regimen(id: UUID(), ester: "Estradiol Enanthate (EEn)", doseMilligramsOfEster: 4,
                    route: .intramuscular, intervalHours: 1.234 * 24, effectiveFrom: start,
                    effectiveUntil: nil, timeZoneIdentifier: "UTC"), through: horizon)
        let source = TestTrackingRepository(regimens: [original])
        let file = try await DataExporter(repository: source).makeFile()
        let directory = URL.temporaryDirectory.appending(path: "backup-precision-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = FileTrackingRepository(baseURL: directory)
        try await DataImporter(repository: destination).importData(file.data)
        let model = RegimenViewModel(repository: destination, clock: { horizon })

        await model.load()

        #expect(model.hasLoaded)
        #expect(model.loadError == nil)
        let restored = try #require(try await destination.regimens().first)
        for originalEvent in original.injectionEvents {
            let restoredEvent = try #require(restored.injectionEvents.first { $0.id == originalEvent.id })
            #expect(restoredEvent.scheduledAt == originalEvent.scheduledAt)
        }
    }
}

extension BackupTimestampRoundTripTests {
    @Test(arguments: [1.234, 3.333, 1.001, 7.0], [721_692_800.0, 0.12345678901234566])
    func fractionalDatesSurviveMixedBackupAndRepeatedLoads(days: Double, referenceSeconds: Double) async throws {
        let start = Date(timeIntervalSinceReferenceDate: referenceSeconds)
        let originals = try [RegimenSubstance.estradiol, .progesterone].map { treatment in
            try correctedRegimen(start: start, days: days, treatment: treatment)
        }
        let checkIn = CheckIn(id: UUID(), recordedAt: start.addingTimeInterval(0.123456789),
                              mood: 5, libido: 6, energy: 7)
        let data = try await exportedData(regimens: originals, checkIns: [checkIn])
        let directory = URL.temporaryDirectory.appending(path: "backup-mixed-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try await DataImporter(repository: FileTrackingRepository(baseURL: directory)).importData(data)

        for iteration in 0..<2 {
            let repository = FileTrackingRepository(baseURL: directory)
            let now = start.addingTimeInterval(Double(10 + iteration) * 86_400)
            let model = RegimenViewModel(repository: repository, clock: { now })
            await model.load()
            #expect(model.hasLoaded)
            #expect(model.loadError == nil)
            let restored = try await repository.regimens()
            for original in originals {
                let value = try #require(restored.first { $0.id == original.id })
                #expect(value.effectiveFrom == original.effectiveFrom)
                #expect(value.effectiveUntil == original.effectiveUntil)
                #expect(value.intervalHours == original.intervalHours)
                #expect(value.treatment == original.treatment)
                try assertOriginalEvents(original.injectionEvents, in: value.injectionEvents)
            }
            let restoredCheckIns = try await repository.checkIns()
            #expect(restoredCheckIns.first?.recordedAt == checkIn.recordedAt)
            let topLevel = try await repository.injectionEvents()
            try assertOriginalEvents(originals.flatMap(\.injectionEvents), in: topLevel)
        }
    }

    @Test(arguments: [0.0, 0.12345678901234566, -0.12345678901234566, 721_692_800.1234568])
    func currentBackupUsesExactReferenceEpochNumbers(referenceSeconds: Double) async throws {
        let date = Date(timeIntervalSinceReferenceDate: referenceSeconds)
        let checkIn = CheckIn(id: UUID(), recordedAt: date, mood: 1, libido: 2, energy: 3)
        let data = try await exportedData(regimens: [], checkIns: [checkIn])
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let records = try #require(object["checkIns"] as? [[String: Any]])
        let number = try #require(records.first?["recordedAt"] as? NSNumber)
        #expect(object["formatVersion"] as? Int == 3)
        #expect(number.doubleValue == date.timeIntervalSinceReferenceDate)
        let restored = try DataImportValidator().decodeAndValidate(data)
        #expect(restored.checkIns.first?.recordedAt == date)
    }

    private func exportedData(regimens: [Regimen], checkIns: [CheckIn]) async throws -> Data {
        let source = TestTrackingRepository(regimens: regimens)
        for event in regimens.flatMap(\.injectionEvents) { try await source.save(event) }
        await source.seed(checkIns: checkIns)
        return try await DataExporter(repository: source).makeFile().data
    }

    private func correctedRegimen(start: Date, days: Double, treatment: RegimenSubstance) throws -> Regimen {
        let progesterone = treatment == .progesterone
        let regimen = try Regimen(id: UUID(),
            ester: progesterone ? RegimenSubstance.progesteroneFormulation : "Estradiol Enanthate (EEn)",
            doseMilligramsOfEster: progesterone ? 100 : 4, route: progesterone ? .oral : .intramuscular,
            intervalHours: days * 24, effectiveFrom: start,
            effectiveUntil: start.addingTimeInterval(400 * 86_400 + 0.123456789),
            timeZoneIdentifier: "UTC", substance: progesterone ? .progesterone : nil)
        var result = try InjectionSchedule().extending(regimen, through: start.addingTimeInterval(20 * 86_400))
        try #require(result.injectionEvents.count >= 3)
        result.injectionEvents[0].adjustment = .confirmed
        result.injectionEvents[1].adjustment = .moved(
            actualAt: result.injectionEvents[1].scheduledAt.addingTimeInterval(123.123456789))
        result.injectionEvents[2].adjustment = .skipped
        result.injectionEvents.append(InjectionEvent(id: UUID(), regimenID: result.id,
            scheduledAt: start.addingTimeInterval(0.123456789), doseMilligramsOfEster: 1,
            adjustment: .confirmed, isIndividual: true))
        result.injectionEvents.sort { $0.scheduledAt < $1.scheduledAt }
        return result
    }

    private func assertOriginalEvents(_ originals: [InjectionEvent], in restored: [InjectionEvent]) throws {
        for original in originals {
            let value = try #require(restored.first { $0.id == original.id })
            #expect(value.regimenID == original.regimenID)
            #expect(value.scheduledAt == original.scheduledAt)
            #expect(value.adjustment == original.adjustment)
            #expect(value.isIndividual == original.isIndividual)
            #expect(value.doseMilligramsOfEster == original.doseMilligramsOfEster)
        }
    }
}
