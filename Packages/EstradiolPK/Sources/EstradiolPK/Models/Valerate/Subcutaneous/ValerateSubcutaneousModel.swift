import Foundation

/// Experimental approximation of an approximation: Estrannaise EV IM with 10% lower depot release.
/// The SC adjustment is assumed, not fitted to SC data or clinically validated.
/// Carrier oil is not accounted for.
/// Source: https://github.com/WHSAH/estrannaise.js, commit 47198c4 (src/models.js, src/modeldata.js).
/// Copyright (c) 2025 alix; MIT license, included in LICENSE-Estrannaise.txt.
public struct ValerateSubcutaneousModel: PredictionModel {
    public let modelIdentifier = "fembie/valerate-subcutaneous/im-k1-90-percent/v1"
    public let modelSource = """
        Experimental EV SC: an approximation of an approximation. Estrannaise IM with an assumed \
        10% lower depot release rate; not fitted to SC data or clinically validated. Carrier oil is not accounted for.
        """

    public init() { }

    public func predict(doses: [DoseAdministration], at timestamps: [Date]) throws -> [PredictionPoint] {
        guard doses.allSatisfy({ $0.timestamp.timeIntervalSinceReferenceDate.isFinite
            && $0.milligramsOfEster.isFinite && $0.milligramsOfEster >= 0 }),
              timestamps.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw ValeratePredictionError.invalidInput
        }

        // Rates are per day; dose is milligrams of ester, output is pg/mL.
        let scale = 478.0
        let depotRate = 0.236 * 0.9 // 0.2124/day; provisional SC hypothesis.
        let serumEsterRate = 4.85
        let estradiolRate = 1.24
        let depotCoefficient = 1 / ((depotRate - serumEsterRate) * (depotRate - estradiolRate))
        let serumEsterCoefficient = -1 / ((depotRate - serumEsterRate) * (serumEsterRate - estradiolRate))
        let estradiolCoefficient = 1 / ((depotRate - estradiolRate) * (serumEsterRate - estradiolRate))

        return try timestamps.map { timestamp in
            var level = 0.0
            var ratePerDay = 0.0
            for dose in doses {
                let days = timestamp.timeIntervalSince(dose.timestamp) / 86_400
                guard days > 0, dose.milligramsOfEster > 0 else { continue }
                let factor = dose.milligramsOfEster * scale * depotRate * serumEsterRate
                let term1 = depotCoefficient * exp(-depotRate * days)
                let term2 = serumEsterCoefficient * exp(-serumEsterRate * days)
                let term3 = estradiolCoefficient * exp(-estradiolRate * days)
                level += factor * max(0, term1 + term2 + term3)
                ratePerDay += factor * (-depotRate * term1 - serumEsterRate * term2 - estradiolRate * term3)
            }
            guard level.isFinite, ratePerDay.isFinite else {
                throw ValeratePredictionError.nonFiniteResult
            }
            return PredictionPoint(timestamp: timestamp, estradiolPicogramsPerMilliliter: level,
                rateOfChangePicogramsPerMilliliterPerHour: ratePerDay / 24)
        }
    }
}
