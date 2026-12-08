import Foundation
import Testing
@testable import EstradiolPK

struct UndecylateIntramuscularModelTests {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private let model = UndecylateIntramuscularModel()

    // Executed from e2Curve3C and PKParameters["EUn im"] in Estrannaise commit
    // 47198c4e0738849e9ac5b51605a477a5a6a1e814 (src/models.js and src/modeldata.js).
    @Test func matchesPinnedJavaScriptSingleDoseFixturesIncludingLongTail() throws {
        let days = [-1.0, 0, 0.25, 1, 3, 7, 14, 28, 60, 90, 180]
        let expected = [0.0, 0, 0.8416512862000524, 2.9825942813761674,
                        3.41643825605991, 3.1935831137460178, 2.829538758376117,
                        2.221213605070991, 1.2773322399690965, 0.760388125560023,
                        0.16040935143471677]
        let result = try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: 1)],
                                       at: days.map { origin.addingTimeInterval($0 * 86_400) })
        #expect(result.count == expected.count)
        for (point, value) in zip(result, expected) {
            #expect(abs(point.estradiolPicogramsPerMilliliter - value) < 1e-12)
        }
        #expect(model.modelIdentifier == "estrannaise/undecylate-intramuscular/v1")
        #expect(model.modelSource == "Model source: Estrannaise by alix")
    }

    @Test func matchesPinnedJavaScriptRepeatedDoseFixtures() throws {
        let doseDays = [0.0, 28, 56, 84]
        let doses = doseDays.map {
            DoseAdministration(timestamp: origin.addingTimeInterval($0 * 86_400), milligramsOfEster: 4)
        }
        let result = try model.predict(doses: doses,
                                       at: [35.0, 90].map { origin.addingTimeInterval($0 * 86_400) })
        #expect(abs(result[0].estradiolPicogramsPerMilliliter - 20.646379032454753) < 1e-12)
        #expect(abs(result[1].estradiolPicogramsPerMilliliter - 28.98365757069841) < 1e-12)
    }

    @Test func analyticDerivativeMatchesFiniteDifferenceInHours() throws {
        let doses = [DoseAdministration(timestamp: origin, milligramsOfEster: 4)]
        for day in [0.25, 1, 3, 7, 28, 90, 180] {
            let date = origin.addingTimeInterval(day * 86_400)
            let result = try model.predict(doses: doses,
                at: [date.addingTimeInterval(-30), date, date.addingTimeInterval(30)])
            let numericalPerHour = (result[2].estradiolPicogramsPerMilliliter
                                    - result[0].estradiolPicogramsPerMilliliter) * 60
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
        let later = DoseAdministration(timestamp: origin.addingTimeInterval(28 * 86_400), milligramsOfEster: 2)
        let timestamps = [90.0, 35, 7, 35].map { origin.addingTimeInterval($0 * 86_400) }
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
            #expect(throws: UndecylatePredictionError.invalidInput) {
                try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: dose)], at: [origin])
            }
        }
    }

    @Test func rejectsNonFiniteDoseAndSampleDatesEvenForEmptyOrZeroHistory() {
        for value in [Double.nan, .infinity, -.infinity] {
            let date = Date(timeIntervalSinceReferenceDate: value)
            #expect(throws: UndecylatePredictionError.invalidInput) {
                try model.predict(doses: [.init(timestamp: date, milligramsOfEster: 0)], at: [])
            }
            #expect(throws: UndecylatePredictionError.invalidInput) {
                try model.predict(doses: [], at: [date])
            }
        }
    }

    @Test func rejectsOverflowingFiniteDoseInsteadOfReturningNonFiniteResults() {
        #expect(throws: UndecylatePredictionError.nonFiniteResult) {
            try model.predict(doses: [.init(timestamp: origin, milligramsOfEster: .greatestFiniteMagnitude)],
                              at: [origin.addingTimeInterval(86_400)])
        }
    }
}
