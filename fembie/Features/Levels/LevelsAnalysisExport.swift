import Foundation
import EstradiolPK

/// Analysis data has its own format and is not an importable backup.
nonisolated struct LevelsAnalysisExport: Encodable {
    struct EstradiolSample: Encodable {
        let timestamp: Date
        let level: Double
        let rateOfChange: Double
    }

    struct ProgesteroneSample: Encodable {
        let timestamp: Date
        let level: Double
    }

    struct SampleRange: Encodable {
        let start: Date
        let end: Date
    }

    let formatVersion = 1
    let generatedAt: Date
    let forecastStartsAfter: Date
    let interpretation = "Hormone values are model estimates, not measured blood levels. "
        + "Values after forecastStartsAfter are forecasts. Progesterone is an approximation "
        + "of an approximation and is not clinically validated."
    let estradiolUnit = "pg/mL"
    let estradiolRateUnit = "pg/mL/hour"
    let progesteroneUnit = "ng/mL"
    let wellbeingScale = "0 to 10"
    let estradiolModel: String?
    let calibration: String?
    let estradiolRange: SampleRange?
    let progesteroneRange: SampleRange?
    let estradiol: [EstradiolSample]
    let progesterone: [ProgesteroneSample]
    let wellbeing: [CheckIn]

    init(generatedAt: Date, estradiolModel: String?, calibration: String?,
         estradiol: [PredictionPoint], progesterone: [ProgesteronePoint], wellbeing: [CheckIn]) {
        self.generatedAt = generatedAt
        self.forecastStartsAfter = generatedAt
        self.estradiolModel = estradiolModel
        self.calibration = calibration
        if let first = estradiol.map(\.timestamp).min(), let last = estradiol.map(\.timestamp).max() {
            self.estradiolRange = SampleRange(start: first, end: last)
        } else {
            self.estradiolRange = nil
        }
        if let first = progesterone.map(\.timestamp).min(), let last = progesterone.map(\.timestamp).max() {
            self.progesteroneRange = SampleRange(start: first, end: last)
        } else {
            self.progesteroneRange = nil
        }
        self.estradiol = estradiol.map {
            EstradiolSample(timestamp: $0.timestamp, level: $0.estradiolPicogramsPerMilliliter,
                            rateOfChange: $0.rateOfChangePicogramsPerMilliliterPerHour)
        }
        self.progesterone = progesterone.map {
            ProgesteroneSample(timestamp: $0.timestamp, level: $0.nanogramsPerMilliliter)
        }
        self.wellbeing = wellbeing
    }

    func makeFile() throws -> DataExportFile {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601.time(includingFractionalSeconds: true)))
        }
        return DataExportFile(data: try encoder.encode(self), fileName: "fembie-levels-analysis.json")
    }
}
