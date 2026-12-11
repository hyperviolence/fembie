import Foundation
import Testing
@testable import EstradiolPK

struct ValerateSubcutaneousModelTests {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private let model = ValerateSubcutaneousModel()

    // Independent 50-digit Decimal Taylor matrix-exponential integration of the compartment ODE.
    // Parameters: [478, 0.2124, 4.85, 1.24]; values are mathematical fixtures, not clinical observations.
    @Test func matchesIndependentSingleDoseFixturesIncludingLongTail() throws {
        let days = [-1.0, 0, 0.25, 1, 3, 7, 14, 28, 60, 90]
        let expected = [0.0, 0.0, 9.374792419227536, 45.371288861805375,
                        51.4186879874904, 23.33878002086182, 5.281878149869123,
                        0.2700042634721358, 0.00030168789674137053, 5.155056726029606e-07]
        let result = try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: 1)],
                                       at: days.map { origin.addingTimeInterval($0 * 86_400) })
        #expect(result.count == expected.count)
        for (point, value) in zip(result, expected) {
            #expect(abs(point.estradiolPicogramsPerMilliliter - value) < 1e-12)
        }
        #expect(model.modelIdentifier == "fembie/valerate-subcutaneous/im-k1-90-percent/v1")
        #expect(model.modelSource.contains("approximation of an approximation"))
        #expect(model.modelSource.contains("not fitted to SC data or clinically validated"))
        #expect(model.modelSource.contains("Carrier oil is not accounted for"))
    }

    @Test func matchesIndependentRepeatedDoseFixtures() throws {
        let doseDays = [0.0, 7, 14, 21]
        let doses = doseDays.map {
            DoseAdministration(timestamp: origin.addingTimeInterval($0 * 86_400), milligramsOfEster: 4)
        }
        let result = try model.predict(doses: doses,
                                       at: [10.0, 24].map { origin.addingTimeInterval($0 * 86_400) })
        #expect(abs(result[0].estradiolPicogramsPerMilliliter - 255.08375098376243) < 1e-12)
        #expect(abs(result[1].estradiolPicogramsPerMilliliter - 268.7812207801289) < 1e-12)
    }

    @Test func analyticDerivativeMatchesFiniteDifferenceInHours() throws {
        let doses = [DoseAdministration(timestamp: origin, milligramsOfEster: 4)]
        for day in [0.25, 1, 3, 7, 14, 28, 60, 90] {
            let date = origin.addingTimeInterval(day * 86_400)
            let result = try model.predict(doses: doses,
                at: [date.addingTimeInterval(-1), date, date.addingTimeInterval(1)])
            let numericalPerHour = (result[2].estradiolPicogramsPerMilliliter
                                    - result[0].estradiolPicogramsPerMilliliter) * 1_800
            #expect(abs(result[1].rateOfChangePicogramsPerMilliliterPerHour - numericalPerHour) < 1e-6)
        }
    }

    @Test func noContributionBeforeOrAtDoseAndNoInstantaneousJump() throws {
        let doses = [DoseAdministration(timestamp: origin, milligramsOfEster: 4)]
        let result = try model.predict(doses: doses,
                                       at: [-1.0, 0, 0.001].map { origin.addingTimeInterval($0) })
        for point in result.prefix(2) {
            #expect(point.estradiolPicogramsPerMilliliter == 0)
            #expect(point.rateOfChangePicogramsPerMilliliterPerHour == 0)
        }
        #expect(result[2].estradiolPicogramsPerMilliliter >= 0)
        #expect(result[2].estradiolPicogramsPerMilliliter < 1e-9)
        #expect(result[2].rateOfChangePicogramsPerMilliliterPerHour.isFinite)
    }

    @Test func zeroDosesEmptyHistoryAndEmptyTimestampsAreHandled() throws {
        for doses in [[], [DoseAdministration(timestamp: origin, milligramsOfEster: 0)]] {
            let point = try #require(model.predict(doses: doses,
                at: [origin.addingTimeInterval(86_400)]).first)
            #expect(point.estradiolPicogramsPerMilliliter == 0)
            #expect(point.rateOfChangePicogramsPerMilliliterPerHour == 0)
        }
        #expect(try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: 4)], at: []).isEmpty)
    }

    @Test func doseSuperpositionPreservesInputOrderingAndDuplicatesAccumulate() throws {
        let earlier = DoseAdministration(timestamp: origin, milligramsOfEster: 1)
        let later = DoseAdministration(timestamp: origin.addingTimeInterval(7 * 86_400), milligramsOfEster: 2)
        let timestamps = [28.0, 10, 3, 10].map { origin.addingTimeInterval($0 * 86_400) }
        let combined = try model.predict(doses: [later, earlier], at: timestamps)
        let first = try model.predict(doses: [earlier], at: timestamps)
        let second = try model.predict(doses: [later], at: timestamps)
        #expect(combined.map(\.timestamp) == timestamps)
        for index in timestamps.indices {
            #expect(abs(combined[index].estradiolPicogramsPerMilliliter
                        - first[index].estradiolPicogramsPerMilliliter
                        - second[index].estradiolPicogramsPerMilliliter) < 1e-12)
            #expect(abs(combined[index].rateOfChangePicogramsPerMilliliterPerHour
                        - first[index].rateOfChangePicogramsPerMilliliterPerHour
                        - second[index].rateOfChangePicogramsPerMilliliterPerHour) < 1e-12)
        }
        let duplicate = try model.predict(doses: [earlier, earlier], at: timestamps)
        for index in timestamps.indices {
            #expect(abs(duplicate[index].estradiolPicogramsPerMilliliter
                        - 2 * first[index].estradiolPicogramsPerMilliliter) < 1e-12)
        }
    }

    @Test func rejectsInvalidDoseAmounts() {
        for dose in [-1.0, .nan, .infinity, -.infinity] {
            #expect(throws: ValeratePredictionError.invalidInput) {
                try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: dose)], at: [origin])
            }
        }
    }

    @Test func rejectsNonFiniteDoseAndSampleDatesEvenForEmptyOrZeroHistory() {
        for value in [Double.nan, .infinity, -.infinity] {
            let date = Date(timeIntervalSinceReferenceDate: value)
            #expect(throws: ValeratePredictionError.invalidInput) {
                try model.predict(doses: [.init(timestamp: date, milligramsOfEster: 0)], at: [])
            }
            #expect(throws: ValeratePredictionError.invalidInput) {
                try model.predict(doses: [], at: [date])
            }
        }
    }

    @Test func rejectsOverflowingFiniteDoseInsteadOfReturningNonFiniteResults() {
        #expect(throws: ValeratePredictionError.nonFiniteResult) {
            try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: .greatestFiniteMagnitude)],
                              at: [origin.addingTimeInterval(86_400)])
        }
    }

    @Test func matchesIndependentCompartmentODEThroughThreeMonths() throws {
        // Independent RK4 integration of D'=-k1*D, S'=k1*D-k2*S, E'=k2*S-k3*E.
        // No closed-form exponential coefficients from the production implementation.
        let step = 0.001
        let days = [0.25, 1, 3, 7, 14, 28, 60, 90]
        let points = try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: 1)],
                                       at: days.map { origin.addingTimeInterval($0 * 86_400) })
        var depot = 1.0
        var serumEster = 0.0
        var estradiol = 0.0
        var index = 0
        func slopes(_ depot: Double, _ serumEster: Double, _ estradiol: Double) -> CompartmentSlopes {
            CompartmentSlopes(depot: -0.2124 * depot,
                              serumEster: 0.2124 * depot - 4.85 * serumEster,
                              estradiol: 4.85 * serumEster - 1.24 * estradiol)
        }
        for (day, point) in zip(days, points) {
            let target = Int((day / step).rounded())
            while index < target {
                let firstStage = slopes(depot, serumEster, estradiol)
                let secondStage = slopes(depot + step * firstStage.depot / 2,
                                         serumEster + step * firstStage.serumEster / 2,
                                         estradiol + step * firstStage.estradiol / 2)
                let thirdStage = slopes(depot + step * secondStage.depot / 2,
                                        serumEster + step * secondStage.serumEster / 2,
                                        estradiol + step * secondStage.estradiol / 2)
                let fourthStage = slopes(depot + step * thirdStage.depot,
                                         serumEster + step * thirdStage.serumEster,
                                         estradiol + step * thirdStage.estradiol)
                depot += step * (firstStage.depot + 2 * secondStage.depot
                                 + 2 * thirdStage.depot + fourthStage.depot) / 6
                serumEster += step * (firstStage.serumEster + 2 * secondStage.serumEster
                                     + 2 * thirdStage.serumEster + fourthStage.serumEster) / 6
                estradiol += step * (firstStage.estradiol + 2 * secondStage.estradiol
                                    + 2 * thirdStage.estradiol + fourthStage.estradiol) / 6
                index += 1
            }
            #expect(abs(point.estradiolPicogramsPerMilliliter - 478.0 * estradiol) < 1e-8)
            let rate = slopes(depot, serumEster, estradiol).estradiol * 478.0 / 24
            #expect(abs(point.rateOfChangePicogramsPerMilliliterPerHour - rate) < 1e-8)
        }
        #expect(try #require(points.last).estradiolPicogramsPerMilliliter > 0)
    }

    @Test func reducedDepotRatePreservesAsymptoticModeledExposure() throws {
        // Simpson integration out to 200 days makes the remaining tail negligible.
        // The three-compartment AUC identity is dose*d/k3, independent of k1/k2.
        let step = 0.005
        let intervals = 40_000
        let timestamps = (0...intervals).map { origin.addingTimeInterval(Double($0) * step * 86_400) }
        let dose = DoseAdministration(timestamp: origin, milligramsOfEster: 1)
        let models: [any PredictionModel] = [model, ValerateIntramuscularModel()]
        for candidate in models {
            let points = try candidate.predict(doses: [dose], at: timestamps)
            let weighted = points.enumerated().reduce(0.0) { total, item in
                let weight = item.offset == 0 || item.offset == intervals
                    ? 1.0 : (item.offset.isMultiple(of: 2) ? 2 : 4)
                return total + weight * item.element.estradiolPicogramsPerMilliliter
            }
            #expect(abs(weighted * step / 3 - 478.0 / 1.24) < 1e-4)
        }
    }

    private struct CompartmentSlopes {
        let depot: Double
        let serumEster: Double
        let estradiol: Double
    }
}
