import Foundation
import Testing
import EstradiolPK
@testable import fembie

struct UndecylateIntegrationTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @MainActor @Test func selectingUndecylateDefaultsToIMAndPersistsLegacyRepresentation() async throws {
        let directory = URL.temporaryDirectory.appending(path: "Undecylate-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        let start = start
        let model = RegimenViewModel(repository: repository, locale: Locale(identifier: "en_US"), clock: { start })
        model.selectedRoute = .subcutaneous
        model.selectedEster = .estradiolUndecyclate
        #expect(model.selectedRoute == .intramuscular)
        #expect(EsterRoutes.getRoutes(ester: .estradiolUndecyclate) == [.intramuscular, .subcutaneous])
        #expect(EstradiolType.estradiolUndecyclate.rawValue == "eun")
        #expect(EstradiolType.estradiolUndecyclate.displayName == "Estradiol Undecyclate (EUn)")
        model.dose = "4"
        model.interval = "28"
        #expect(await model.saveRegimen())
        let saved = try #require(model.savedRegimen)
        #expect(saved.ester == "Estradiol Undecyclate (EUn)")
        #expect(saved.route == .intramuscular)
        #expect(saved.intervalHours == 28 * 24)
        let reloaded = RegimenViewModel(repository: FileTrackingRepository(baseURL: directory), clock: { start })
        await reloaded.load()
        let restored = try #require(reloaded.savedRegimen)
        #expect(restored.id == saved.id)
        #expect(restored.ester == saved.ester)
        #expect(LevelsPredictionCalculator.model(for: restored)?.modelIdentifier
                == "estrannaise/undecylate-intramuscular/v1")
        reloaded.beginEditing(restored)
        #expect(reloaded.selectedEster == .estradiolUndecyclate)
        #expect(reloaded.selectedRoute == .intramuscular)
        #expect(reloaded.canSave)
    }

    @MainActor @Test func unsupportedImportedOralRegimenStaysUnchangedUntilExplicitRouteChoice() async throws {
        let start = start
        let regimen = try Regimen(id: UUID(), ester: "Estradiol Undecyclate (EUn)",
            doseMilligramsOfEster: 4, route: .oral, intervalHours: 28 * 24,
            effectiveFrom: start, effectiveUntil: nil, timeZoneIdentifier: "UTC")
        let repository = TestTrackingRepository(regimens: [regimen])
        let model = RegimenViewModel(repository: repository, clock: { start })
        await model.load()
        let loaded = try #require(model.savedRegimen)
        #expect(loaded.route == .oral)
        #expect(LevelsPredictionCalculator.model(for: loaded) == nil)
        model.beginEditing(loaded)
        #expect(model.selectedRoute == .oral)
        #expect(!model.canSave)
        #expect(!(await model.saveRegimen()))
        #expect(try await repository.regimens().first?.route == .oral)
        model.selectedRoute = .intramuscular
        #expect(model.canSave)
        #expect(await model.saveRegimen())
        #expect(try await repository.regimens().first?.route == .intramuscular)
    }

    @MainActor @Test func unsupportedRoutesNeverFallBackToIMOrSaveStandaloneDoses() async throws {
        let repository = TestTrackingRepository()
        let start = start
        let model = RegimenViewModel(repository: repository, clock: { start })
        await model.load()
        for route in EstradiolRoute.allCases where route != .intramuscular && route != .subcutaneous {
            let regimen = try Regimen(id: UUID(), ester: EstradiolType.estradiolUndecyclate.displayName,
                doseMilligramsOfEster: 4, route: route, intervalHours: 28 * 24,
                effectiveFrom: start, effectiveUntil: nil, timeZoneIdentifier: "UTC")
            #expect(LevelsPredictionCalculator.model(for: regimen) == nil)
            await #expect(throws: LevelsPredictionError.self) {
                try await LevelsPredictionCalculator().predict(regimen: regimen, now: start)
            }
            await #expect(throws: LevelsPredictionError.self) {
                try await model.addStandaloneDose(ester: .estradiolUndecyclate, route: route,
                                                  date: start, doseText: "4", color: nil)
            }
        }
        #expect(try await repository.regimens().isEmpty)
    }

    @MainActor @Test func skippedAndMovedDosesUseTheirActualAdministrationTime() async throws {
        let draft = try Regimen(id: UUID(), ester: EstradiolType.estradiolUndecyclate.displayName,
            doseMilligramsOfEster: 4, route: .intramuscular, intervalHours: 28 * 24,
            effectiveFrom: start, effectiveUntil: nil, timeZoneIdentifier: "UTC")
        var regimen = try InjectionSchedule().extending(draft, through: start.addingTimeInterval(56 * 86_400))
        regimen.injectionEvents[0].adjustment = .skipped
        let moved = start.addingTimeInterval(30 * 86_400)
        regimen.injectionEvents[1].adjustment = .moved(actualAt: moved)
        let now = start.addingTimeInterval(35 * 86_400)
        let model = LevelsViewModel()
        await model.refresh(input: LevelsPredictionInput(regimen: regimen), now: now)
        let current = try #require(model.current)
        let expected = try UndecylateIntramuscularModel().predict(
            doses: [.init(timestamp: moved, milligramsOfEster: 4)], at: [now])[0]
        #expect(abs(current.estradiolPicogramsPerMilliliter - expected.estradiolPicogramsPerMilliliter) < 1e-9)
        #expect(abs(current.rateOfChangePicogramsPerMilliliterPerHour
                    - expected.rateOfChangePicogramsPerMilliliterPerHour) < 1e-9)
        #expect(model.modelIdentifier == "estrannaise/undecylate-intramuscular/v1")
        #expect(model.modelSource == "Model source: Estrannaise by alix")
        #expect(model.message == nil)
    }

    @Test func recurringScheduleIncludesDay28ExcludesEndBoundaryAndRetainsBothDoseTails() async throws {
        let end = start.addingTimeInterval(56 * 86_400)
        let draft = try Regimen(id: UUID(), ester: EstradiolType.estradiolUndecyclate.displayName,
            doseMilligramsOfEster: 4, route: .intramuscular, intervalHours: 28 * 24,
            effectiveFrom: start, effectiveUntil: end, timeZoneIdentifier: "UTC")
        let regimen = try InjectionSchedule().extending(draft, through: end.addingTimeInterval(90 * 86_400))
        let secondDose = start.addingTimeInterval(28 * 86_400)
        #expect(regimen.injectionEvents.map(\.scheduledAt) == [start, secondDose])
        let now = start.addingTimeInterval(90 * 86_400)
        let points = try await LevelsPredictionCalculator().predict(regimen: regimen, now: now)
        let current = try #require(points.first { $0.timestamp == now })
        let expected = try UndecylateIntramuscularModel().predict(doses: [
            .init(timestamp: start, milligramsOfEster: 4),
            .init(timestamp: secondDose, milligramsOfEster: 4)
        ], at: [now])[0]
        #expect(current.estradiolPicogramsPerMilliliter > 0)
        #expect(abs(current.estradiolPicogramsPerMilliliter - expected.estradiolPicogramsPerMilliliter) < 1e-9)
        #expect(abs(current.rateOfChangePicogramsPerMilliliterPerHour
                    - expected.rateOfChangePicogramsPerMilliliterPerHour) < 1e-9)
    }

    @Test func mixedModelsKeepUndecylateLongTailAndSumTheirOwnResponses() async throws {
        let eun = try Regimen(id: UUID(), ester: EstradiolType.estradiolUndecyclate.displayName,
            doseMilligramsOfEster: 4, route: .intramuscular, intervalHours: 28 * 24,
            effectiveFrom: start, effectiveUntil: start.addingTimeInterval(86_400), timeZoneIdentifier: "UTC")
        let laterStart = start.addingTimeInterval(89 * 86_400)
        let valerate = try Regimen(id: UUID(), ester: EstradiolType.estradiolValerate.displayName,
            doseMilligramsOfEster: 2, route: .intramuscular, intervalHours: 7 * 24,
            effectiveFrom: laterStart, effectiveUntil: nil, timeZoneIdentifier: "UTC")
        let now = start.addingTimeInterval(90 * 86_400)
        let combined = try await LevelsPredictionCalculator().predict(regimens: [eun, valerate], now: now)
        let current = try #require(combined.first { $0.timestamp == now })
        let eunExpected = try UndecylateIntramuscularModel().predict(
            doses: [.init(timestamp: start, milligramsOfEster: 4)], at: [now])[0]
        let evExpected = try ValerateIntramuscularModel().predict(
            doses: [.init(timestamp: laterStart, milligramsOfEster: 2)], at: [now])[0]
        #expect(eunExpected.estradiolPicogramsPerMilliliter > 0)
        #expect(abs(current.estradiolPicogramsPerMilliliter
                    - eunExpected.estradiolPicogramsPerMilliliter - evExpected.estradiolPicogramsPerMilliliter) < 1e-9)
        #expect(abs(current.rateOfChangePicogramsPerMilliliterPerHour
                    - eunExpected.rateOfChangePicogramsPerMilliliterPerHour
                    - evExpected.rateOfChangePicogramsPerMilliliterPerHour) < 1e-9)
    }
}
