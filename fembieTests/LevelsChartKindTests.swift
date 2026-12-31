import Foundation
import Testing
@testable import fembie

@MainActor
struct LevelsChartKindTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func detailKindsHaveIndependentUnitsAndLegends() {
        #expect(LevelsChartKind.estradiol.unit == "pg/mL")
        #expect(LevelsChartKind.progesterone.unit == "ng/mL")
        #expect(LevelsChartKind.estradiolRateOfChange.unit == "pg/mL/hour")
        #expect(LevelsChartKind.progesterone.seriesLabel == "P4")
        #expect(LevelsChartKind.progesterone.title == "Estimated progesterone")
        #expect(LevelsChartKind.estradiol.seriesLabel == "E2")
        #expect(LevelsChartKind.estradiolRateOfChange.seriesLabel == "dE2/dt")
    }

    @Test func detailInputPartitionsHormonesAndRestrictsCalibrationToE2() throws {
        let (estradiol, progesterone) = try regimens()
        let lab = LabResult(id: UUID(), test: .estradiol, value: 155, unit: "pg/mL", recordedAt: now)
        let input = LevelsPredictionInput(regimens: [estradiol, progesterone],
                                          calibrationEnabled: true, calibrationResult: lab)
        let progesteroneInput = LevelsChartKind.progesterone.input(from: input)
        #expect(progesteroneInput.regimens.map { $0.id } == [progesterone.id])
        #expect(!progesteroneInput.calibrationEnabled)
        #expect(progesteroneInput.calibrationResult == nil)
        for kind in [LevelsChartKind.estradiol, .estradiolRateOfChange] {
            let filtered = kind.input(from: input)
            #expect(filtered.regimens.map { $0.id } == [estradiol.id])
            #expect(filtered.calibrationEnabled)
            #expect(filtered.calibrationResult == lab)
        }
    }

    @Test func progesteroneOnlyDetailKeepsOwnSelectionWithoutE2State() async throws {
        let (estradiol, progesterone) = try regimens()
        let model = LevelsViewModel()
        let input = LevelsChartKind.progesterone.input(from: LevelsPredictionInput(regimens: [estradiol, progesterone]))
        await model.refresh(input: input, now: now, horizon: .detail)
        #expect(model.current == nil)
        #expect(model.calibrationMessage == nil)
        #expect(model.currentProgesterone != nil)
        #expect(!model.renderedProgesteronePoints.isEmpty)
        let date = now.addingTimeInterval(37 * 60)
        model.selectPoint(nearestTo: date)
        let selected = try #require(model.selectedProgesterone)
        #expect(abs(selected.timestamp.timeIntervalSince(date)) <= 900)
        #expect(selected.nanogramsPerMilliliter >= OralProgesteroneModel.baseline)
        #expect(model.selectedPoint == nil)
    }

    private func regimens() throws -> (Regimen, Regimen) {
        let estradiol = try Regimen(id: UUID(), ester: "Estradiol Enanthate (EEn)",
            doseMilligramsOfEster: 5, route: .intramuscular, intervalHours: 168,
            effectiveFrom: now.addingTimeInterval(-86_400), effectiveUntil: nil, timeZoneIdentifier: "UTC")
        let progesterone = try Regimen(id: UUID(), ester: RegimenSubstance.progesteroneFormulation,
            doseMilligramsOfEster: 100, route: .oral, intervalHours: 24,
            effectiveFrom: now.addingTimeInterval(-86_400), effectiveUntil: nil,
            timeZoneIdentifier: "UTC", substance: .progesterone)
        return (estradiol, progesterone)
    }
}
