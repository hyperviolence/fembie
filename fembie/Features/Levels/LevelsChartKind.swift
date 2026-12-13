import Foundation

nonisolated enum LevelsChartKind: String, Hashable, Sendable {
    case estradiol
    case progesterone
    case estradiolRateOfChange

    var title: String {
        switch self {
        case .estradiol: "Estimated estradiol"
        case .progesterone: "Estimated progesterone"
        case .estradiolRateOfChange: "Rate of change"
        }
    }

    var seriesLabel: String {
        switch self {
        case .estradiol: "E2"
        case .progesterone: "P4"
        case .estradiolRateOfChange: "dE2/dt"
        }
    }

    var unit: String {
        switch self {
        case .estradiol: "pg/mL"
        case .progesterone: "ng/mL"
        case .estradiolRateOfChange: "pg/mL/hour"
        }
    }

    func input(from input: LevelsPredictionInput) -> LevelsPredictionInput {
        let treatment: RegimenSubstance = self == .progesterone ? .progesterone : .estradiol
        return LevelsPredictionInput(regimens: input.regimens.filter { $0.treatment == treatment },
                                     isActive: input.isActive,
                                     calibrationEnabled: treatment == .estradiol && input.calibrationEnabled,
                                     calibrationResult: treatment == .estradiol ? input.calibrationResult : nil)
    }
}
