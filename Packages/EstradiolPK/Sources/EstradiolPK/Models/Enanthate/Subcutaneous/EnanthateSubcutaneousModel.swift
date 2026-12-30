import Foundation

/// Adaptation of Estrannaise's EEn IM model with a 10% lower depot release rate.
/// The SC rate adjustment is a modeling assumption, not an independently fitted parameter.
/// Source: https://github.com/WHSAH/estrannaise.js (models.js, modeldata.js).
/// Copyright (c) 2025 alix; MIT license, included in LICENSE-Estrannaise.txt.
public struct EnanthateSubcutaneousModel: PredictionModel {
    public let modelIdentifier = "fembie/enanthate-subcutaneous/im-k1-90-percent/v1"
    public let modelSource = "Modified Estrannaise's EEn IM model with a 10% lower depot release rate."

    public init() { }

    public func predict(doses: [DoseAdministration], at timestamps: [Date]) throws -> [PredictionPoint] {
        guard doses.allSatisfy({ $0.timestamp.timeIntervalSinceReferenceDate.isFinite
            && $0.milligramsOfEster.isFinite && $0.milligramsOfEster >= 0 }),
              timestamps.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw EnanthatePredictionError.invalidInput
        }

        // Rates are per day; dose is milligrams of ester, output is pg/mL.
        let scale = 191.4
        let rateOne = 0.119 * 0.9 // 0.1071 per day; 10% below the IM depot release rate.
        let rateTwo = 0.601
        let rateThree = 0.402
        let coefficientOne = 1 / ((rateOne - rateTwo) * (rateOne - rateThree))
        let coefficientTwo = -1 / ((rateOne - rateTwo) * (rateTwo - rateThree))
        let coefficientThree = 1 / ((rateOne - rateThree) * (rateTwo - rateThree))

        return try timestamps.map { timestamp in
            var level = 0.0
            var ratePerDay = 0.0
            for dose in doses {
                let days = timestamp.timeIntervalSince(dose.timestamp) / 86_400
                guard days > 0, dose.milligramsOfEster > 0 else { continue }
                let factor = dose.milligramsOfEster * scale * rateOne * rateTwo
                let term1 = coefficientOne * exp(-rateOne * days)
                let term2 = coefficientTwo * exp(-rateTwo * days)
                let term3 = coefficientThree * exp(-rateThree * days)
                level += factor * max(0, term1 + term2 + term3)
                ratePerDay += factor * (-rateOne * term1 - rateTwo * term2 - rateThree * term3)
            }
            guard level.isFinite, ratePerDay.isFinite else {
                throw EnanthatePredictionError.nonFiniteResult
            }
            return PredictionPoint(timestamp: timestamp, estradiolPicogramsPerMilliliter: level,
                rateOfChangePicogramsPerMilliliterPerHour: ratePerDay / 24)
        }
    }
}
