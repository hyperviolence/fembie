import Foundation

/// Native port of Estrannaise's EUn IM single-dose model and parameter set.
/// Source: https://github.com/WHSAH/estrannaise.js, commit 47198c4 (src/models.js, src/modeldata.js).
/// This numerical port is not a clinically validated individual prediction.
/// Copyright (c) 2025 alix; MIT license, included in LICENSE-Estrannaise.txt.
public struct UndecylateIntramuscularModel: PredictionModel {
    public let modelIdentifier = "estrannaise/undecylate-intramuscular/v1"
    public let modelSource = "Model source: Estrannaise by alix"

    public init() { }

    public func predict(doses: [DoseAdministration], at timestamps: [Date]) throws -> [PredictionPoint] {
        guard doses.allSatisfy({ $0.timestamp.timeIntervalSinceReferenceDate.isFinite
            && $0.milligramsOfEster.isFinite && $0.milligramsOfEster >= 0 }),
              timestamps.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw UndecylatePredictionError.invalidInput
        }

        // Rates are per day; dose is milligrams of ester, output is pg/mL.
        let scale = 471.5
        let rateOne = 0.01729
        let rateTwo = 6.528
        let rateThree = 2.285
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
                throw UndecylatePredictionError.nonFiniteResult
            }
            return PredictionPoint(timestamp: timestamp, estradiolPicogramsPerMilliliter: level,
                rateOfChangePicogramsPerMilliliterPerHour: ratePerDay / 24)
        }
    }
}
