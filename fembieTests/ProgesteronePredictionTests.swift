import Foundation
import Testing
import EstradiolPK
@testable import fembie

@MainActor
struct ProgesteronePredictionTests {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    private func dose(amount: Double = 100, hours: Double = 0,
                      adjustment: InjectionAdjustment = .confirmed) throws -> Regimen {
        let date = epoch.addingTimeInterval(hours * 3_600)
        var regimen = try Regimen(id: UUID(), ester: RegimenSubstance.progesteroneFormulation,
                                  doseMilligramsOfEster: amount, route: .oral, intervalHours: 24,
                                  effectiveFrom: date, effectiveUntil: nil, timeZoneIdentifier: "UTC",
                                  substance: .progesterone)
        regimen.individualDoseOnly = true
        regimen.injectionEvents = [InjectionEvent(id: UUID(), regimenID: regimen.id, scheduledAt: date,
                                                  doseMilligramsOfEster: amount, adjustment: adjustment,
                                                  isIndividual: true)]
        return regimen
    }

    @Test(arguments: [(0.25, 0.8618113497905795), (0.5, 1.2059010777015797),
                      (1.0, 1.4776922434282445), (2.0, 1.2951897411588136),
                      (24.0, 0.300000070198771), (48.0, 0.30000000000000016)])
    func productionEngineMatchesIndependentExponentialFixtures(_ hours: Double, _ expected: Double) async throws {
        let now = epoch.addingTimeInterval(hours * 3_600)
        let points = try await ProgesteronePredictionCalculator().predict(regimens: [dose()], now: now, horizon: .chart)
        let current = try #require(points.first { $0.timestamp == now })
        #expect(abs(current.nanogramsPerMilliliter - expected) < 1e-11)
        #expect(points.allSatisfy { $0.nanogramsPerMilliliter >= 0.3 && $0.nanogramsPerMilliliter.isFinite })
    }

    @Test func scaledDosesAccumulateWithoutDuplicatingBaseline() async throws {
        let now = epoch.addingTimeInterval(2 * 3_600)
        let points = try await ProgesteronePredictionCalculator().predict(
            regimens: [dose(), dose(amount: 200, hours: 1)], now: now, horizon: .chart)
        let current = try #require(points.first { $0.timestamp == now })
        #expect(abs(current.nanogramsPerMilliliter - 3.6505742280153024) < 1e-11)
        #expect(points.first?.nanogramsPerMilliliter == 0.3)
    }

    @Test func skipsMovesAndFutureDosesUseEffectiveAdministrationTimes() async throws {
        let calculator = ProgesteronePredictionCalculator()
        let now = epoch.addingTimeInterval(3_600)
        for regimen in [try dose(adjustment: .skipped), try dose(hours: 2),
                        try dose(adjustment: .moved(actualAt: epoch.addingTimeInterval(7_200)))] {
            let points = try await calculator.predict(regimens: [regimen], now: now, horizon: .chart)
            #expect(points.first { $0.timestamp == now }?.nanogramsPerMilliliter == 0.3)
        }
        let moved = try dose(adjustment: .moved(actualAt: epoch.addingTimeInterval(-3_600)))
        let points = try await calculator.predict(regimens: [moved], now: now, horizon: .chart)
        #expect(abs(try #require(points.first { $0.timestamp == now }).nanogramsPerMilliliter
                    - 1.2951897411588136) < 1e-11)
    }

    @Test func recurringRegimenIncludesNowAndNonGridPeakWithAssumedFutureDoses() async throws {
        var regimen = try dose()
        regimen.individualDoseOnly = nil
        regimen.injectionEvents = []
        let now = epoch.addingTimeInterval(3_601)
        let points = try await ProgesteronePredictionCalculator().predict(regimens: [regimen],
                                                                          now: now, horizon: .chart)
        let peakHours = log(0.8658212735014442 / 0.857248785473437) / (0.8658212735014442 - 0.857248785473437)
        #expect(points.contains { $0.timestamp == epoch.addingTimeInterval(peakHours * 3_600) })
        #expect(points.contains { $0.timestamp == now })
        let tomorrow = try #require(points.first { $0.timestamp == epoch.addingTimeInterval(25 * 3_600) })
        #expect(tomorrow.nanogramsPerMilliliter > 1.47)
        #expect(points.count < 5_000)
    }

    @Test func p4OnlyAndMixedViewModelsKeepUnitsAndCalibrationSeparate() async throws {
        let model = LevelsViewModel()
        let now = epoch.addingTimeInterval(3_600)
        await model.refresh(input: .init(regimens: [try dose()], calibrationEnabled: true), now: now)
        #expect(model.current == nil)
        #expect(model.currentProgesterone != nil)
        #expect(model.calibrationMessage == nil)
        model.selectPoint(nearestTo: now)
        #expect(model.selectedProgesterone?.timestamp == now)
        #expect(model.selectedPoint == nil)
        await model.refresh(input: .init(regimens: []), now: now)
        #expect(model.progesteronePoints.isEmpty)
        #expect(model.currentProgesterone == nil)
    }

    @Test func regimenAndStandaloneDosePersistTheirHormoneAndRecordedAmounts() async throws {
        let directory = URL.temporaryDirectory.appending(path: "P4-form-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        let model = RegimenViewModel(repository: repository, locale: Locale(identifier: "en_US"), clock: { epoch })
        await model.load()
        model.selectedSubstance = .progesterone
        model.dose = "200"
        model.interval = "1"
        #expect(await model.saveRegimen())
        let saved = try #require(model.regimens.first)
        #expect(saved.treatment == .progesterone)
        #expect(saved.route == .oral)
        try await model.addIndividualDose(regimenID: saved.id, date: epoch, doseText: "100")
        model.beginEditing(try #require(model.regimens.first))
        model.dose = "150"
        #expect(await model.saveRegimen())
        #expect(model.regimens.first?.injectionEvents.first(where: \.isIndividual)?.doseMilligramsOfEster == 100)
        try await model.addStandaloneDose(ester: .estradiolEnanthate, route: .oral, date: epoch,
                                          doseText: "100", color: nil, substance: .progesterone)
        let reloaded = try await FileTrackingRepository(baseURL: directory).regimens()
        #expect(reloaded.count == 2)
        #expect(reloaded.allSatisfy { $0.treatment == .progesterone })
        #expect(reloaded.contains { !$0.isRecurring && $0.injectionEvents.count == 1 })
    }

    @Test func addingProgesteronePreservesEstradiolReminders() async throws {
        let suite = "P4-reminders-\(UUID())"
        let settings = try #require(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let scheduler = TestRegimenNotificationScheduler()
        let model = RegimenNotificationViewModel(settings: settings, scheduler: scheduler)
        model.preferences.enabled = true
        let estradiol = try Regimen(id: UUID(), ester: EstradiolType.estradiolEnanthate.displayName,
                                    doseMilligramsOfEster: 5, route: .intramuscular, intervalHours: 168,
                                    effectiveFrom: epoch.addingTimeInterval(14_400), effectiveUntil: nil,
                                    timeZoneIdentifier: "UTC")
        let extended = try InjectionSchedule().extending(estradiol, through: epoch.addingTimeInterval(90 * 86_400))
        await model.refresh(regimens: [extended], now: epoch)
        let originalIDs = Set(scheduler.events.map(\.id))
        await model.refresh(regimens: [extended, extended, try dose(hours: 5, adjustment: .none)], now: epoch)
        #expect(!originalIDs.isEmpty)
        #expect(originalIDs.isSubset(of: Set(scheduler.events.map(\.id))))
        #expect(scheduler.events.count > originalIDs.count)
        #expect(Set(scheduler.events.map(\.id)).count == scheduler.events.count)
    }
    @Test func extremeFiniteConcentrationsFailInsteadOfTurningIntoBaseline() async throws {
        var regimen = try dose(amount: Double.greatestFiniteMagnitude)
        regimen.injectionEvents = (0..<101).map { _ in
            InjectionEvent(id: UUID(), regimenID: regimen.id, scheduledAt: epoch,
                           doseMilligramsOfEster: Double.greatestFiniteMagnitude,
                           adjustment: .confirmed, isIndividual: true)
        }
        await #expect(throws: (any Error).self) {
            try await ProgesteronePredictionCalculator().predict(regimens: [regimen], now: epoch, horizon: .chart)
        }
    }

    @Test func extremeFiniteDateSpanIsRejectedBeforeIntegerConversion() async throws {
        var regimen = try dose()
        regimen.effectiveFrom = Date(timeIntervalSinceReferenceDate: -Double.greatestFiniteMagnitude)
        await #expect(throws: (any Error).self) {
            try await ProgesteronePredictionCalculator().predict(
                regimens: [regimen], now: Date(timeIntervalSinceReferenceDate: Double.greatestFiniteMagnitude),
                horizon: .detail)
        }
    }

    @Test func longDailyHistoryKeepsEveryPeakInsideArbitraryPastWeek() async throws {
        var regimen = try dose()
        regimen.individualDoseOnly = nil
        regimen.injectionEvents = []
        let now = epoch.addingTimeInterval(10 * 365 * 86_400)
        let points = try await ProgesteronePredictionCalculator().predict(regimens: [regimen],
                                                                          now: now, horizon: .detail)
        let rendered = ProgesteroneChartSeries.downsample(points, retaining: now)
        let windowStart = epoch.addingTimeInterval(1_234 * 86_400)
        let windowEnd = windowStart.addingTimeInterval(7 * 86_400)
        let expected = points.filter { $0.isDoseLandmark && (windowStart...windowEnd).contains($0.timestamp) }
        let retained = Set(rendered.map(\.timestamp))
        #expect(expected.count >= 21)
        #expect(expected.allSatisfy { retained.contains($0.timestamp) })
        #expect(rendered.count < 30_000)
        for day in 1_234..<1_241 {
            for hour in [0.0, 0.5, 2, 4, 8] {
                let expectedDate = epoch.addingTimeInterval(Double(day) * 86_400 + hour * 3_600)
                #expect(retained.contains(expectedDate))
            }
        }
    }

    @Test func mixedLabCalibrationCannotAlterP4AndInvalidP4CannotHideE2() async throws {
        let model = LevelsViewModel()
        let now = epoch.addingTimeInterval(3_600)
        let estradiol = try Regimen(id: UUID(), ester: EstradiolType.estradiolEnanthate.displayName,
                                    doseMilligramsOfEster: 5, route: .intramuscular, intervalHours: 168,
                                    effectiveFrom: epoch, effectiveUntil: nil, timeZoneIdentifier: "UTC")
        let progesterone = try dose()
        await model.refresh(input: .init(regimens: [estradiol, progesterone]), now: now)
        let originalP4 = model.progesteronePoints
        let lab = LabResult(id: UUID(), test: .estradiol, value: 155, recordedAt: now)
        await model.refresh(input: .init(regimens: [estradiol, progesterone], calibrationEnabled: true,
                                         calibrationResult: lab), now: now)
        #expect(model.current?.estradiolPicogramsPerMilliliter == 155)
        #expect(model.progesteronePoints == originalP4)
        var invalid = progesterone
        invalid.route = .intramuscular
        await model.refresh(input: .init(regimens: [estradiol, invalid]), now: now)
        #expect(model.current != nil)
        #expect(model.progesteroneMessage != nil)
        #expect(model.progesteronePoints.isEmpty)
    }

}
