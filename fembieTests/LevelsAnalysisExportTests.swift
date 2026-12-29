import Foundation
import Testing
import EstradiolPK
@testable import fembie

struct LevelsAnalysisExportTests {
    @Test func encodesGraphSamplesAndWellbeingWithUnitsAndFractionalDates() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000.125)
        let metric = CustomWellbeingRating(id: UUID(), label: "Sleep", lowLabel: "Poor", highLabel: "Good", value: 7)
        let checkIn = CheckIn(id: UUID(), recordedAt: now.addingTimeInterval(-86_400),
                              mood: 3, libido: 4, energy: 5, customRatings: [metric])
        let export = LevelsAnalysisExport(generatedAt: now, estradiolModel: "Model", calibration: "Applied",
            estradiol: [PredictionPoint(timestamp: now, estradiolPicogramsPerMilliliter: 120,
                                        rateOfChangePicogramsPerMilliliterPerHour: -2),
                        PredictionPoint(timestamp: now.addingTimeInterval(86_400),
                                        estradiolPicogramsPerMilliliter: 121,
                                        rateOfChangePicogramsPerMilliliterPerHour: 1)],
            progesterone: [ProgesteronePoint(timestamp: now.addingTimeInterval(86_400), nanogramsPerMilliliter: 1.5),
                           ProgesteronePoint(timestamp: now.addingTimeInterval(172_800), nanogramsPerMilliliter: 2)],
            wellbeing: [checkIn])
        let object = try #require(JSONSerialization.jsonObject(with: export.makeFile().data) as? [String: Any])
        #expect(object["estradiolUnit"] as? String == "pg/mL")
        #expect(object["estradiolRateUnit"] as? String == "pg/mL/hour")
        #expect(object["progesteroneUnit"] as? String == "ng/mL")
        #expect(object["generatedAt"] as? String == "2023-11-14T22:13:20.125Z")
        let range = try #require(object["estradiolRange"] as? [String: String])
        #expect(range["start"] == "2023-11-14T22:13:20.125Z")
        #expect(range["end"] == "2023-11-15T22:13:20.125Z")
        let progesteroneRange = try #require(object["progesteroneRange"] as? [String: String])
        #expect(progesteroneRange["start"] == "2023-11-15T22:13:20.125Z")
        #expect(progesteroneRange["end"] == "2023-11-16T22:13:20.125Z")
        #expect(object["forecastStartsAfter"] as? String == "2023-11-14T22:13:20.125Z")
        let estradiol = try #require((object["estradiol"] as? [[String: Any]])?.first)
        #expect(estradiol["timestamp"] as? String == "2023-11-14T22:13:20.125Z")
        #expect(estradiol["level"] as? Double == 120)
        #expect(estradiol["rateOfChange"] as? Double == -2)
        let progesterone = try #require((object["progesterone"] as? [[String: Any]])?.first)
        #expect(progesterone["timestamp"] as? String == "2023-11-15T22:13:20.125Z")
        #expect(progesterone["level"] as? Double == 1.5)
        let recorded = try #require((object["wellbeing"] as? [[String: Any]])?.first)
        let custom = try #require((recorded["customRatings"] as? [[String: Any]])?.first)
        #expect(custom["label"] as? String == "Sleep")
        #expect(custom["value"] as? Double == 7)
        #expect(recorded["recordedAt"] as? String == "2023-11-13T22:13:20.125Z")
    }

    @Test func emptyAndSingleSubstanceRemainDistinct() throws {
        let now = Date(timeIntervalSince1970: 0)
        let empty = LevelsAnalysisExport(generatedAt: now, estradiolModel: nil, calibration: nil,
                                         estradiol: [], progesterone: [], wellbeing: [])
        let object = try #require(JSONSerialization.jsonObject(with: empty.makeFile().data) as? [String: Any])
        #expect(object["estradiolRange"] == nil)
        #expect(object["progesteroneRange"] == nil)
        #expect((object["estradiol"] as? [Any])?.isEmpty == true)
        #expect((object["progesterone"] as? [Any])?.isEmpty == true)
        let single = LevelsAnalysisExport(generatedAt: now, estradiolModel: nil, calibration: nil,
            estradiol: [], progesterone: [ProgesteronePoint(timestamp: now, nanogramsPerMilliliter: 2)], wellbeing: [])
        let singleObject = try #require(JSONSerialization.jsonObject(with: single.makeFile().data) as? [String: Any])
        #expect((singleObject["estradiol"] as? [Any])?.isEmpty == true)
        #expect((singleObject["progesterone"] as? [Any])?.count == 1)
    }
}

@MainActor
struct LevelsAnalysisExportPreparationTests {
    @Test func checkInLoadFailureIsSurfaced() async throws {
        let repository = TestTrackingRepository()
        let regimens = RegimenViewModel(repository: repository)
        await regimens.load()
        await repository.configure(failReads: true)
        let checkIns = CheckInViewModel(repository: repository)
        let labs = LabResultsViewModel(repository: repository)
        await #expect(throws: LevelsAnalysisExportPreparer.PreparationError.self) {
            try await LevelsAnalysisExportPreparer().makeFile(regimens: regimens, checkIns: checkIns, labResults: labs)
        }
        #expect(checkIns.historyError != nil)
    }

    @Test func busyCheckInsCannotProduceAnIncompleteExport() async throws {
        let repository = TestTrackingRepository()
        let regimens = RegimenViewModel(repository: repository)
        await regimens.load()
        await repository.configure(writeDelay: .seconds(1))
        let checkIns = CheckInViewModel(repository: repository)
        let labs = LabResultsViewModel(repository: repository)
        let saving = Task { await checkIns.saveCheckIn(date: .now, mood: 5, libido: 5, energy: 5) }
        while !checkIns.isBusy { await Task.yield() }
        await #expect(throws: LevelsAnalysisExportPreparer.PreparationError.self) {
            try await LevelsAnalysisExportPreparer().makeFile(regimens: regimens, checkIns: checkIns, labResults: labs)
        }
        await saving.value
    }

    @Test func calibrationLoadFailureIsSurfaced() async throws {
        let repository = TestTrackingRepository()
        let regimens = RegimenViewModel(repository: repository)
        let checkIns = CheckInViewModel(repository: repository)
        await regimens.load()
        await checkIns.loadCheckIns()
        await repository.configure(failReads: true)
        let settings = try #require(UserDefaults(suiteName: "LevelsAnalysisExportTests-\(UUID())"))
        let labs = LabResultsViewModel(repository: repository, settings: settings)
        labs.useLatestE2ResultForCalibration = true
        await #expect(throws: LevelsAnalysisExportPreparer.PreparationError.self) {
            try await LevelsAnalysisExportPreparer().makeFile(regimens: regimens, checkIns: checkIns, labResults: labs)
        }
        #expect(labs.message != nil)
    }
}
