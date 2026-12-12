import Foundation
import Testing
import EstradiolPK
@testable import fembie

@MainActor
struct ProgesteroneIntegrationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func progesterone() throws -> Regimen {
        try Regimen(id: UUID(), ester: RegimenSubstance.progesteroneFormulation,
                    doseMilligramsOfEster: 100, route: .oral, intervalHours: 24,
                    effectiveFrom: now, effectiveUntil: nil, timeZoneIdentifier: "UTC", substance: .progesterone)
    }

    private func estradiol() throws -> Regimen {
        try Regimen(id: UUID(), ester: EstradiolType.estradiolEnanthate.displayName,
                    doseMilligramsOfEster: 5, route: .intramuscular, intervalHours: 168,
                    effectiveFrom: now, effectiveUntil: nil, timeZoneIdentifier: "UTC")
    }

    @Test func legacyRegimenDecodesAsEstradiolAndUnknownSubstanceFails() throws {
        let data = try JSONEncoder().encode(estradiol())
        let legacy = try JSONDecoder().decode(Regimen.self, from: data)
        #expect(legacy.substance == nil)
        #expect(legacy.treatment == .estradiol)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["substance"] = "unknown"
        let unknown = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Regimen.self, from: unknown) }
    }

    @Test func progesteroneRejectsWrongFormulationAndRoute() throws {
        var value = try progesterone()
        value.route = .intramuscular
        #expect(throws: (any Error).self) { try value.validate() }
        value.route = .oral
        value.ester = EstradiolType.estradiolEnanthate.displayName
        #expect(throws: (any Error).self) { try value.validate() }
    }

    @Test func mixedExportRoundTripsAndKeepsLegacyFormatForE2Only() throws {
        let mixed = try DataExport(regimens: [estradiol(), progesterone()], injectionEvents: [], checkIns: [])
        #expect(mixed.formatVersion == 2)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoded = try DataImportValidator().decodeAndValidate(encoder.encode(mixed))
        #expect(decoded.regimens.map(\.treatment) == [.estradiol, .progesterone])
        let legacy = try DataExport(regimens: [estradiol()], injectionEvents: [], checkIns: [])
        #expect(legacy.formatVersion == 1)
    }

    @Test func syncFencePersistsAfterDeletionAndRepositoryRestart() async throws {
        let directory = URL.temporaryDirectory.appending(path: "P4-sync-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        let value = try progesterone()
        try await repository.save(value)
        #expect(try await repository.syncSnapshot().version == 2)
        try await repository.deleteRegimen(id: value.id)
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.syncSnapshot().version == 2)
        try await restarted.resetRegimenData()
        #expect(try await restarted.syncSnapshot().version == 2)
    }

    @Test func syncMergesVersionFenceAndRejectsP4UnderLegacyVersion() throws {
        var snapshot = SyncSnapshot()
        let value = try progesterone()
        try snapshot.insert(value, key: "regimen/\(value.id)")
        #expect(snapshot.version == 2)
        try snapshot.validate()
        let merged = try SyncSnapshot.merge(local: .init(), remote: .init(), baseline: snapshot)
        #expect(merged.version == 2)
        snapshot.version = 1
        #expect(throws: (any Error).self) { try snapshot.validate() }
    }

    @Test func substanceParticipatesInPredictionRefreshIdentity() throws {
        let initial = try estradiol()
        var changed = initial
        changed.substance = .progesterone
        #expect(LevelsPredictionInput(regimens: [initial]) != LevelsPredictionInput(regimens: [changed]))
    }

    @Test(arguments: EstradiolType.allCases)
    func switchingHormonesRestoresValidEstradiolRoute(_ type: EstradiolType) {
        let model = RegimenViewModel(repository: FileTrackingRepository())
        model.selectedEster = type
        model.selectedSubstance = .progesterone
        #expect(model.selectedRoute == .oral)
        model.selectedSubstance = .estradiol
        #expect(EsterRoutes.getRoutes(ester: type).contains(model.selectedRoute))
    }

    @Test func primaryModelMatchesPythonReferences() throws {
        let references = [(0.5, 1.2059010777016088), (1.0, 1.4776922434282427),
                          (2.0, 1.2951897411588116), (8.0, 0.3226509390228771), (24.0, 0.300000070198771)]
        for (hours, expected) in references {
            let actual = try OralProgesteroneModel().singleDoseConcentration(hours: hours)
            #expect(abs(actual - expected) < 1e-12)
        }
        for invalid in [0, 0.49, 24.01, .infinity, .nan] {
            #expect(throws: (any Error).self) { try OralProgesteroneModel().singleDoseConcentration(hours: invalid) }
        }
    }

    @Test func dualAxisMappingDoesNotChangeConcentrationUnits() {
        let estradiolPoints = [PredictionPoint(timestamp: now, estradiolPicogramsPerMilliliter: 200,
                                  rateOfChangePicogramsPerMilliliterPerHour: -2)]
        let progesteronePoints = [ProgesteronePoint(timestamp: now, nanogramsPerMilliliter: 1.5)]
        let scale = ProgesteroneChartScale(estradiol: estradiolPoints, progesterone: progesteronePoints)
        #expect(abs(scale.progesteroneValue(at: scale.chartValue(for: 1.5)) - 1.5) < 1e-12)
        #expect(scale.axisValues.count == 5)
        #expect(progesteronePoints.first?.nanogramsPerMilliliter == 1.5)
        #expect(estradiolPoints.first?.estradiolPicogramsPerMilliliter == 200)
        let onlyP4 = ProgesteroneChartScale(estradiol: [], progesterone: progesteronePoints)
        #expect(onlyP4.chartValue(for: 1.5).isFinite)
    }

    @Test func progesteroneCannotChangeEstradiolPredictionOrCalibration() async throws {
        let estradiolPoints = try estradiol()
        let calculator = LevelsPredictionCalculator()
        let original = try await calculator.predict(regimens: [estradiolPoints], now: now)
        let mixed = try await calculator.predict(regimens: [estradiolPoints, progesterone()], now: now)
        #expect(original.map(\.timestamp) == mixed.map(\.timestamp))
        #expect(original.map(\.estradiolPicogramsPerMilliliter) == mixed.map(\.estradiolPicogramsPerMilliliter))
        #expect(LevelsPredictionCalculator.model(for: try progesterone()) == nil)
        let lab = LabResult(id: UUID(), test: .e2, value: 155, recordedAt: now)
        let calibrated = try await calculator.predict(regimens: [estradiolPoints], now: now, calibrationResult: lab)
        let calibratedMixed = try await calculator.predict(regimens: [estradiolPoints, progesterone()],
                                                           now: now, calibrationResult: lab)
        #expect(calibrated.map(\.estradiolPicogramsPerMilliliter)
                == calibratedMixed.map(\.estradiolPicogramsPerMilliliter))
        #expect(calibrated.map(\.rateOfChangePicogramsPerMilliliterPerHour)
                == calibratedMixed.map(\.rateOfChangePicogramsPerMilliliterPerHour))
    }
    @Test func downsamplingPreservesExtremaAndCurrentWithoutChangingUnits() {
        let points = (0..<12_000).map { index in
            ProgesteronePoint(timestamp: now.addingTimeInterval(Double(index)),
                              nanogramsPerMilliliter: index == 4_321 ? 100 : Double(index % 17))
        }
        let currentDate = now.addingTimeInterval(5_555)
        let rendered = ProgesteroneChartSeries.downsample(points, retaining: currentDate)
        #expect(rendered.count <= 3_002)
        #expect(rendered.first == points.first)
        #expect(rendered.last == points.last)
        #expect(rendered.contains(points[4_321]))
        #expect(rendered.contains(points[5_555]))
        #expect(rendered.map(\.timestamp) == rendered.map(\.timestamp).sorted())
    }

    @Test func extremeFiniteChartAxesStayFinite() {
        let point = ProgesteronePoint(timestamp: now, nanogramsPerMilliliter: .greatestFiniteMagnitude)
        let scale = ProgesteroneChartScale(estradiol: [], progesterone: [point])
        #expect(scale.progesteroneUpperBound.isFinite)
        #expect(scale.axisValues.allSatisfy { $0.isFinite })
        #expect(scale.chartValue(for: point.nanogramsPerMilliliter).isFinite)
    }

    @Test func explicitE2ExportsWithoutNewKeysForLegacyImporters() throws {
        var value = try estradiol()
        value.substance = .estradiol
        let export = DataExport(regimens: [value], injectionEvents: [], checkIns: [])
        let data = try JSONEncoder().encode(export)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let regimens = try #require(object["regimens"] as? [[String: Any]])
        #expect(object["formatVersion"] as? Int == 1)
        #expect(regimens.first?["substance"] == nil)
    }

}
