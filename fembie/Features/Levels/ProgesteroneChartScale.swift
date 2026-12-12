import Foundation
import EstradiolPK

/// A visual coordinate conversion only. Never converts ng/mL into E2 concentrations.
nonisolated struct ProgesteroneChartScale: Sendable {
    let estradiolUpperBound: Double
    let progesteroneUpperBound: Double

    init(estradiol: [PredictionPoint], progesterone: [ProgesteronePoint]) {
        estradiolUpperBound = Self.upperBound(estradiol.map(\.estradiolPicogramsPerMilliliter), minimum: 1)
        progesteroneUpperBound = Self.upperBound(progesterone.map(\.nanogramsPerMilliliter), minimum: 0.5)
    }

    private static func upperBound(_ values: [Double], minimum: Double) -> Double {
        let maximum = max(minimum, values.filter(\.isFinite).max() ?? 0)
        return maximum > Double.greatestFiniteMagnitude / 1.1 ? maximum : maximum * 1.1
    }

    func chartValue(for nanogramsPerMilliliter: Double) -> Double {
        nanogramsPerMilliliter / progesteroneUpperBound * estradiolUpperBound
    }

    func progesteroneValue(at chartValue: Double) -> Double {
        chartValue / estradiolUpperBound * progesteroneUpperBound
    }

    var axisValues: [Double] {
        (0...4).map { Double($0) / 4 * estradiolUpperBound }
    }
}
