import Foundation

/// Native progesterone concentrations; never maps P4 onto an estradiol axis.
nonisolated struct ProgesteroneChartDomain {
    let upperBound: Double

    var axisValues: [Double] {
        (0...4).map { (Double($0) / 4) * upperBound }
    }

    init(points: [ProgesteronePoint]) {
        let maximum = max(0.5, points.map(\.nanogramsPerMilliliter).max() ?? 0)
        upperBound = maximum > Double.greatestFiniteMagnitude / 1.1 ? maximum : maximum * 1.1
    }
}
