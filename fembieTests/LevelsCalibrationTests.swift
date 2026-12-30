import Foundation
import Testing
import EstradiolPK
@testable import fembie

struct LevelsCalibrationTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func regimen() throws -> Regimen {
        try Regimen(id: UUID(), ester: "Estradiol Enanthate (EEn)", doseMilligramsOfEster: 10,
                    route: .intramuscular, intervalHours: 168, effectiveFrom: start,
                    effectiveUntil: nil, timeZoneIdentifier: "Europe/Istanbul")
    }

    @Test func subtractsTwoHundredAcrossTheEntireCurve() async throws {
        let regimen = try regimen()
        let calculator = LevelsPredictionCalculator()
        let labDate = start.addingTimeInterval(3 * 86400 + 1800)
        let now = labDate.addingTimeInterval(86400 + 900)
        let reference = try await calculator.predict(regimen: regimen, now: labDate)
        let baseline = try #require(reference.first { $0.timestamp == labDate })
        #expect(baseline.estradiolPicogramsPerMilliliter > 200)
        let lab = LabResult(id: UUID(), test: .estradiol,
                            value: baseline.estradiolPicogramsPerMilliliter - 200, recordedAt: labDate)
        let raw = try await calculator.predict(regimen: regimen, now: now)
        let adjusted = try await calculator.predict(regimen: regimen, now: now, calibrationResult: lab)
        let anchored = try #require(adjusted.first { $0.timestamp == labDate })
        #expect(abs(anchored.estradiolPicogramsPerMilliliter - lab.value) < 1e-9)
        let adjustedByDate = Dictionary(uniqueKeysWithValues: adjusted.map { ($0.timestamp, $0) })
        for point in raw {
            let actual = try #require(adjustedByDate[point.timestamp])
            let expected = max(0, point.estradiolPicogramsPerMilliliter - 200)
            #expect(abs(actual.estradiolPicogramsPerMilliliter - expected) < 1e-9)
            let expectedRate = expected == 0 ? 0 : point.rateOfChangePicogramsPerMilliliterPerHour
            #expect(actual.rateOfChangePicogramsPerMilliliterPerHour == expectedRate)
        }
    }

    @MainActor @Test func savedTroughResultCalibratesDisplayedLevelTo155() async throws {
        let directory = URL.temporaryDirectory.appending(path: "TroughCalibrationTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let settingsName = "TroughCalibrationTests-\(UUID())"
        let settings = try #require(UserDefaults(suiteName: settingsName))
        defer { settings.removePersistentDomain(forName: settingsName) }
        let repository = FileTrackingRepository(baseURL: directory)
        let regimen = try regimen()
        // After twenty weekly doses, sample immediately before the next injection.
        let troughDate = start.addingTimeInterval(20 * regimen.intervalHours * 3600)
        let labs = LabResultsViewModel(repository: repository,
                                      locale: Locale(identifier: "en_US"), settings: settings)
        labs.test = .estradiol
        labs.value = "155"
        labs.recordedAt = troughDate
        await labs.save()
        #expect(labs.didSave)
        #expect(labs.message == nil)

        let reloadedLabs = LabResultsViewModel(repository: FileTrackingRepository(baseURL: directory),
                                              settings: settings)
        await reloadedLabs.load()
        let lab = try #require(reloadedLabs.latestE2Result)
        #expect(lab.value == 155)
        #expect(lab.recordedAt == troughDate)
        let levels = LevelsViewModel()
        await levels.refresh(input: LevelsPredictionInput(regimen: regimen), now: troughDate)
        let rawTrough = try #require(levels.current)
        #expect(rawTrough.estradiolPicogramsPerMilliliter > 300)

        reloadedLabs.useLatestE2ResultForCalibration = true
        await levels.refresh(input: LevelsPredictionInput(regimen: regimen, calibrationEnabled: true,
                                                         calibrationResult: reloadedLabs.latestE2Result),
                             now: troughDate)
        let calibratedTrough = try #require(levels.current)
        #expect(abs(calibratedTrough.estradiolPicogramsPerMilliliter - 155) < 1e-9)
        #expect(levels.message == nil)
        #expect(levels.calibrationMessage?.contains("Adjusted using") == true)
        let nextTroughDate = troughDate.addingTimeInterval(regimen.intervalHours * 3600)
        let nextTrough = try #require(levels.points.first { $0.timestamp == nextTroughDate })
        #expect(abs(nextTrough.estradiolPicogramsPerMilliliter - 155) < 0.01)

        reloadedLabs.useLatestE2ResultForCalibration = false
        await levels.refresh(input: LevelsPredictionInput(regimen: regimen), now: troughDate)
        #expect(levels.current?.estradiolPicogramsPerMilliliter == rawTrough.estradiolPicogramsPerMilliliter)
        #expect(levels.calibrationMessage == nil)
    }

    @MainActor @Test func detailHorizonUsesTheSavedCalibration() async throws {
        let regimen = try regimen()
        let labDate = start.addingTimeInterval(3 * 86400 + 1800)
        let now = labDate.addingTimeInterval(86400 + 900)
        let referencePoints = try await LevelsPredictionCalculator().predict(
            regimen: regimen,
            now: labDate,
            horizon: .detail
        )
        let reference = try #require(referencePoints.first { $0.timestamp == labDate })
        let lab = LabResult(
            id: UUID(),
            test: .estradiol,
            value: reference.estradiolPicogramsPerMilliliter + 75,
            unit: "pg/mL",
            recordedAt: labDate
        )

        let model = LevelsViewModel()
        await model.refresh(
            input: LevelsPredictionInput(
                regimen: regimen,
                calibrationEnabled: true,
                calibrationResult: lab
            ),
            now: now,
            horizon: .detail
        )

        let adjusted = try #require(model.points.first { $0.timestamp == labDate })
        #expect(abs(adjusted.estradiolPicogramsPerMilliliter - lab.value) < 1e-9)
        #expect(model.calibrationMessage?.contains("Adjusted using") == true)
    }

    @Test func chartHorizonAnchorsCalibrationOutsideVisibleWindow() async throws {
        let regimen = try regimen()
        let calculator = LevelsPredictionCalculator()
        let labDate = start.addingTimeInterval(86_400)
        let now = start.addingTimeInterval(30 * 86_400)
        let reference = try #require(
            await calculator.predict(regimen: regimen, now: labDate).first { $0.timestamp == labDate }
        )
        let lab = LabResult(
            id: UUID(),
            test: .estradiol,
            value: reference.estradiolPicogramsPerMilliliter + 75,
            unit: "pg/mL",
            recordedAt: labDate
        )

        let raw = try await calculator.predict(regimen: regimen, now: now)
        let adjusted = try await calculator.predict(regimen: regimen, now: now, calibrationResult: lab)
        let rawNow = try #require(raw.first { $0.timestamp == now })
        let adjustedNow = try #require(adjusted.first { $0.timestamp == now })

        #expect(abs(adjustedNow.estradiolPicogramsPerMilliliter
            - rawNow.estradiolPicogramsPerMilliliter - 75) < 1e-9)
    }

    @Test func negativeCalibrationOffsetClampsLevelsAtZero() async throws {
        var regimen = try regimen()
        // Keep the next injection outside the prediction window so levels decline.
        regimen.intervalHours = 30 * 24
        let calculator = LevelsPredictionCalculator()
        let labDate = start.addingTimeInterval(14 * 86400)
        let raw = try await calculator.predict(regimen: regimen, now: labDate)
        let baseline = try #require(raw.first { $0.timestamp == labDate })
        #expect(baseline.estradiolPicogramsPerMilliliter > 0)
        let lab = LabResult(id: UUID(), test: .estradiol,
                            value: baseline.estradiolPicogramsPerMilliliter / 2, recordedAt: labDate)
        let offset = lab.value - baseline.estradiolPicogramsPerMilliliter
        let belowZeroWithoutClamping = raw.filter {
            $0.timestamp > labDate && $0.estradiolPicogramsPerMilliliter + offset < 0
        }
        // Ensure this scenario actually exercises the zero floor.
        #expect(!belowZeroWithoutClamping.isEmpty)

        let adjusted = try await calculator.predict(regimen: regimen, now: labDate, calibrationResult: lab)
        #expect(adjusted.allSatisfy { $0.estradiolPicogramsPerMilliliter >= 0 })
        let anchored = try #require(adjusted.first { $0.timestamp == labDate })
        #expect(abs(anchored.estradiolPicogramsPerMilliliter - lab.value) < 1e-9)
        let adjustedByDate = Dictionary(uniqueKeysWithValues: adjusted.map { ($0.timestamp, $0) })
        for point in belowZeroWithoutClamping {
            let clamped = try #require(adjustedByDate[point.timestamp])
            #expect(clamped.estradiolPicogramsPerMilliliter == 0)
            #expect(clamped.rateOfChangePicogramsPerMilliliterPerHour == 0)
        }
    }

    @Test func supportsPositiveOffsetsAndTurningCalibrationOff() async throws {
        let regimen = try regimen()
        let calculator = LevelsPredictionCalculator()
        let date = start.addingTimeInterval(3 * 86400)
        let raw = try await calculator.predict(regimen: regimen, now: date)
        let baseline = try #require(raw.first { $0.timestamp == date })
        let lab = LabResult(id: UUID(), test: .estradiol,
                            value: baseline.estradiolPicogramsPerMilliliter + 50, recordedAt: date)
        let adjusted = try await calculator.predict(regimen: regimen, now: date, calibrationResult: lab)
        for (before, after) in zip(raw, adjusted) where before.timestamp >= date {
            #expect(abs(after.estradiolPicogramsPerMilliliter - before.estradiolPicogramsPerMilliliter - 50) < 1e-9)
            #expect(after.rateOfChangePicogramsPerMilliliterPerHour == before.rateOfChangePicogramsPerMilliliterPerHour)
        }
        let restored = try await calculator.predict(regimen: regimen, now: date, calibrationResult: nil)
        #expect(restored.map(\.estradiolPicogramsPerMilliliter) == raw.map(\.estradiolPicogramsPerMilliliter))
    }

    @MainActor @Test func invalidCalibrationKeepsTheOriginalGraphAvailable() async throws {
        let regimen = try regimen()
        let now = start.addingTimeInterval(5 * 86400)
        let futureLab = LabResult(id: UUID(), test: .estradiol, value: 200, recordedAt: now.addingTimeInterval(86400))
        let model = LevelsViewModel()
        await model.refresh(input: LevelsPredictionInput(regimen: regimen, calibrationResult: futureLab), now: now)
        let raw = try await LevelsPredictionCalculator().predict(regimen: regimen, now: now)
        #expect(model.points.map(\.estradiolPicogramsPerMilliliter) == raw.map(\.estradiolPicogramsPerMilliliter))
        #expect(model.current != nil)
        #expect(model.calibrationMessage?.contains("not applied") == true)
    }

    @Test func labChangesInvalidateThePredictionInput() throws {
        let regimen = try regimen()
        let date = start.addingTimeInterval(86400)
        let lab = LabResult(id: UUID(), test: .estradiol, value: 200, recordedAt: date)
        let edited = LabResult(id: lab.id, test: .estradiol, value: 250, recordedAt: date)
        #expect(
            LevelsPredictionInput(regimen: regimen) != LevelsPredictionInput(regimen: regimen, calibrationResult: lab))
        #expect(LevelsPredictionInput(regimen: regimen, calibrationResult: lab)
                != LevelsPredictionInput(regimen: regimen, calibrationResult: edited))
    }

    @MainActor @Test func calibrationUsesTheNewestE2RegardlessOfOtherLabResults() async throws {
        let directory = URL.temporaryDirectory.appending(path: "LevelsCalibrationTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        let older = LabResult(id: UUID(), test: .estradiol, value: 200, recordedAt: start)
        let newer = LabResult(id: UUID(), test: .estradiol, value: 250, recordedAt: start.addingTimeInterval(86400))
        let unrelated = LabResult(id: UUID(), test: .luteinizingHormone, value: 5,
                                  recordedAt: start.addingTimeInterval(2 * 86400))
        for lab in [newer, older, unrelated] { try await repository.save(lab) }
        let model = LabResultsViewModel(repository: repository)
        await model.load()
        #expect(model.latestE2Result?.id == newer.id)
    }
}
