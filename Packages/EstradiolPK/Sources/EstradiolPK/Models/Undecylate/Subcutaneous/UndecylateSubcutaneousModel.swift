import Foundation

/// Experimental adaptation of Estrannaise EUn IM with a 10% lower depot release rate.
/// The SC adjustment is an assumption, not a fitted SC parameter set.
/// Source: https://github.com/WHSAH/estrannaise.js, commit 47198c4 (src/models.js, src/modeldata.js).
/// This hypothesis is not fitted to SC data or clinically validated.
/// Copyright (c) 2025 alix; MIT license, included in LICENSE-Estrannaise.txt.
public struct UndecylateSubcutaneousModel: PredictionModel {
    public let modelIdentifier = "fembie/undecylate-subcutaneous/im-k1-90-percent/v1"
    public let modelSource = "Experimental fembie assumption: Estrannaise EUn IM with 10% lower depot release; not fitted to SC data or clinically validated."

    public init() { }

    public func predict(doses: [DoseAdministration], at timestamps: [Date]) throws -> [PredictionPoint] {
        guard doses.allSatisfy({ $0.timestamp.timeIntervalSinceReferenceDate.isFinite
            && $0.milligramsOfEster.isFinite && $0.milligramsOfEster >= 0 }),
              timestamps.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw UndecylatePredictionError.invalidInput
        }

        // Rates are per day; dose is milligrams of ester, output is pg/mL.
        let scale = 471.5
        let k1 = 0.01729 * 0.9 // 0.015561/day; provisional SC hypothesis.
        let k2 = 6.528
        let k3 = 2.285
        let a = 1 / ((k1 - k2) * (k1 - k3))
        let b = -1 / ((k1 - k2) * (k2 - k3))
        let c = 1 / ((k1 - k3) * (k2 - k3))

        return try timestamps.map { timestamp in
            var level = 0.0
            var ratePerDay = 0.0
            for dose in doses {
                let days = timestamp.timeIntervalSince(dose.timestamp) / 86_400
                guard days > 0, dose.milligramsOfEster > 0 else { continue }
                let factor = dose.milligramsOfEster * scale * k1 * k2
                let term1 = a * exp(-k1 * days)
                let term2 = b * exp(-k2 * days)
                let term3 = c * exp(-k3 * days)
                level += factor * max(0, term1 + term2 + term3)
                ratePerDay += factor * (-k1 * term1 - k2 * term2 - k3 * term3)
            }
            guard level.isFinite, ratePerDay.isFinite else {
                throw UndecylatePredictionError.nonFiniteResult
            }
            return PredictionPoint(timestamp: timestamp, estradiolPicogramsPerMilliliter: level,
                rateOfChangePicogramsPerMilliliterPerHour: ratePerDay / 24)
        }
    }
}
