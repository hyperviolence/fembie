import Foundation
import Testing
import EstradiolPK
@testable import fembie

struct ValerateSubcutaneousIntegrationTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @MainActor @Test func disclaimerAppliesOnlyToValerateSC() {
        for ester in EstradiolType.allCases {
            for route in EstradiolRoute.allCases {
                #expect(ValerateSubcutaneousNotice.applies(ester: ester, route: route)
                    == (ester == .estradiolValerate && route == .subcutaneous))
            }
        }
    }

    @MainActor @Test func routeSelectionKeepsIMAndSCProvenanceDistinct() {
        let ester = EstradiolType.estradiolValerate.displayName
        let intramuscular = LevelsPredictionCalculator.model(ester: ester, route: .intramuscular)
        let subcutaneous = LevelsPredictionCalculator.model(ester: ester, route: .subcutaneous)
        #expect(intramuscular?.modelIdentifier == "estrannaise/valerate-intramuscular/v1")
        #expect(subcutaneous?.modelIdentifier == "fembie/valerate-subcutaneous/im-k1-90-percent/v1")
        #expect(subcutaneous?.modelSource == """
            Experimental EV SC: an approximation of an approximation. Estrannaise IM with an assumed \
            10% lower depot release rate; not fitted to SC data or clinically validated. \
            Carrier oil is not accounted for.
            """)
        #expect(intramuscular?.modelSource == "Model source: Estrannaise by alix")
        #expect(EsterRoutes.getRoutes(ester: .estradiolValerate) == [.intramuscular, .subcutaneous])
    }

    @MainActor @Test func recurringSCRegimenPersistsAndRestoresWithoutChangingLegacyEster() async throws {
        let directory = URL.temporaryDirectory.appending(path: "ValerateSC-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = start
        let repository = FileTrackingRepository(baseURL: directory)
        let model = RegimenViewModel(repository: repository, locale: Locale(identifier: "en_US"), clock: { start })
        model.selectedEster = .estradiolValerate
        #expect(model.selectedRoute == .intramuscular)
        model.selectedRoute = .subcutaneous
        model.dose = "4"
        model.interval = "7"
        #expect(await model.saveRegimen())
        let saved = try #require(model.savedRegimen)
        #expect(saved.ester == "Estradiol Valerate (EV)")
        #expect(saved.route == .subcutaneous)
        let restoredModel = RegimenViewModel(repository: FileTrackingRepository(baseURL: directory), clock: { start })
        await restoredModel.load()
        let restored = try #require(restoredModel.savedRegimen)
        #expect(restored.id == saved.id)
        #expect(restored.route == .subcutaneous)
        #expect(restored.ester == saved.ester)
        restoredModel.beginEditing(restored)
        #expect(restoredModel.selectedEster == .estradiolValerate)
        #expect(restoredModel.selectedRoute == .subcutaneous)
        #expect(restoredModel.canSave)
        let levels = LevelsViewModel()
        let now = start.addingTimeInterval(3 * 86_400)
        await levels.refresh(input: LevelsPredictionInput(regimen: restored), now: now)
        #expect(levels.message == nil)
        #expect(levels.modelIdentifier == ValerateSubcutaneousModel().modelIdentifier)
        #expect(levels.modelSource == ValerateSubcutaneousModel().modelSource)
        let actual = try #require(levels.current)
        let expected = try ValerateSubcutaneousModel().predict(
            doses: [.init(timestamp: start, milligramsOfEster: 4)], at: [now])[0]
        #expect(abs(actual.estradiolPicogramsPerMilliliter - expected.estradiolPicogramsPerMilliliter) < 1e-9)
    }

    @MainActor @Test func standaloneSCRecordsRoundTripAndExposeExperimentalModel() async throws {
        let directory = URL.temporaryDirectory.appending(path: "StandaloneValerateSC-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = start.addingTimeInterval(3 * 86_400)
        let repository = FileTrackingRepository(baseURL: directory)
        let model = RegimenViewModel(repository: repository, clock: { now })
        await model.load()
        try await model.addStandaloneDose(ester: .estradiolValerate, route: .subcutaneous,
                                          date: start, doseText: "4", color: nil)
        let saved = try #require(model.regimens.first)
        #expect(!saved.isRecurring)
        #expect(saved.route == .subcutaneous)
        #expect(saved.injectionEvents.count == 1)
        #expect(saved.injectionEvents.first?.adjustment == .confirmed)
        let file = try await DataExporter(repository: repository).makeFile()
        let destination = FileTrackingRepository(baseURL: directory.appending(path: "imported"))
        try await DataImporter(repository: destination).importData(file.data)
        let restored = try #require(try await destination.regimens().first)
        #expect(restored.route == .subcutaneous)
        #expect(restored.ester == saved.ester)
        #expect(!restored.isRecurring)
        #expect(restored.injectionEvents.count == 1)
        let levels = LevelsViewModel()
        await levels.refresh(input: LevelsPredictionInput(regimen: restored), now: now)
        #expect(levels.modelIdentifier == ValerateSubcutaneousModel().modelIdentifier)
        #expect(levels.modelSource == ValerateSubcutaneousModel().modelSource)
        #expect(levels.message == nil)
        #expect(try #require(levels.current).estradiolPicogramsPerMilliliter > 0)
    }

    @MainActor @Test func mixedIMAndSCUseTheirRespectiveResponsesAndBothProvenances() async throws {
        let end = start.addingTimeInterval(86_400)
        let intramuscular = try Regimen(id: UUID(), ester: EstradiolType.estradiolValerate.displayName,
            doseMilligramsOfEster: 4, route: .intramuscular, intervalHours: 7 * 24,
            effectiveFrom: start, effectiveUntil: end, timeZoneIdentifier: "UTC")
        let subcutaneous = try Regimen(id: UUID(), ester: EstradiolType.estradiolValerate.displayName,
            doseMilligramsOfEster: 2, route: .subcutaneous, intervalHours: 7 * 24,
            effectiveFrom: start, effectiveUntil: end, timeZoneIdentifier: "UTC")
        let now = start.addingTimeInterval(30 * 86_400)
        let levels = LevelsViewModel()
        await levels.refresh(input: LevelsPredictionInput(regimens: [subcutaneous, intramuscular]), now: now)
        let actual = try #require(levels.current)
        let imPoint = try ValerateIntramuscularModel().predict(
            doses: [.init(timestamp: start, milligramsOfEster: 4)], at: [now])[0]
        let scPoint = try ValerateSubcutaneousModel().predict(
            doses: [.init(timestamp: start, milligramsOfEster: 2)], at: [now])[0]
        #expect(abs(actual.estradiolPicogramsPerMilliliter
                    - imPoint.estradiolPicogramsPerMilliliter - scPoint.estradiolPicogramsPerMilliliter) < 1e-9)
        #expect(abs(actual.rateOfChangePicogramsPerMilliliterPerHour
                    - imPoint.rateOfChangePicogramsPerMilliliterPerHour
                    - scPoint.rateOfChangePicogramsPerMilliliterPerHour) < 1e-9)
        #expect(try #require(levels.modelIdentifier).contains(ValerateSubcutaneousModel().modelIdentifier))
        #expect(try #require(levels.modelIdentifier).contains(ValerateIntramuscularModel().modelIdentifier))
        #expect(levels.modelSource.contains("approximation of an approximation"))
        #expect(levels.modelSource.contains("Model source: Estrannaise by alix"))
    }

    @Test func skippedAndMovedSCDosesUseActualTimesAndPreserveLongTail() async throws {
        let draft = try Regimen(id: UUID(), ester: EstradiolType.estradiolValerate.displayName,
            doseMilligramsOfEster: 4, route: .subcutaneous, intervalHours: 7 * 24,
            effectiveFrom: start, effectiveUntil: start.addingTimeInterval(14 * 86_400), timeZoneIdentifier: "UTC")
        var regimen = try InjectionSchedule().extending(draft, through: start.addingTimeInterval(30 * 86_400))
        regimen.injectionEvents[0].adjustment = .skipped
        let moved = start.addingTimeInterval(9 * 86_400)
        regimen.injectionEvents[1].adjustment = .moved(actualAt: moved)
        let now = start.addingTimeInterval(30 * 86_400)
        let points = try await LevelsPredictionCalculator().predict(regimen: regimen, now: now)
        let actual = try #require(points.first { $0.timestamp == now })
        let expected = try ValerateSubcutaneousModel().predict(
            doses: [.init(timestamp: moved, milligramsOfEster: 4)], at: [now])[0]
        #expect(actual.estradiolPicogramsPerMilliliter > 0)
        #expect(abs(actual.estradiolPicogramsPerMilliliter - expected.estradiolPicogramsPerMilliliter) < 1e-9)
        #expect(abs(actual.rateOfChangePicogramsPerMilliliterPerHour
                    - expected.rateOfChangePicogramsPerMilliliterPerHour) < 1e-9)
    }

    @Test func SCRecurrenceIncludesDay7ExcludesDay14AndRetainsHistoricalDoses() async throws {
        let end = start.addingTimeInterval(14 * 86_400)
        let draft = try Regimen(id: UUID(), ester: EstradiolType.estradiolValerate.displayName,
            doseMilligramsOfEster: 4, route: .subcutaneous, intervalHours: 7 * 24,
            effectiveFrom: start, effectiveUntil: end, timeZoneIdentifier: "UTC")
        let regimen = try InjectionSchedule().extending(draft, through: start.addingTimeInterval(60 * 86_400))
        let secondDose = start.addingTimeInterval(7 * 86_400)
        #expect(regimen.injectionEvents.map(\.scheduledAt) == [start, secondDose])
        let now = start.addingTimeInterval(60 * 86_400)
        let points = try await LevelsPredictionCalculator().predict(regimen: regimen, now: now)
        let actual = try #require(points.first { $0.timestamp == now })
        let expected = try ValerateSubcutaneousModel().predict(doses: [
            .init(timestamp: start, milligramsOfEster: 4),
            .init(timestamp: secondDose, milligramsOfEster: 4)
        ], at: [now])[0]
        #expect(actual.estradiolPicogramsPerMilliliter > 0)
        #expect(abs(actual.estradiolPicogramsPerMilliliter - expected.estradiolPicogramsPerMilliliter) < 1e-9)
    }
}
