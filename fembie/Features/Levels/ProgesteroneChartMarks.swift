import SwiftUI
import Charts

struct ProgesteroneChartMarks: ChartContent {
    let points: [ProgesteronePoint]
    let now: Date
    let scale: ProgesteroneChartScale
    let color: Color

    var body: some ChartContent {
        ForEach(points.filter { $0.timestamp <= now }, id: \.timestamp) { point in
            LineMark(x: .value("Time", point.timestamp),
                     y: .value("Progesterone axis position",
                               scale.chartValue(for: point.nanogramsPerMilliliter)),
                     series: .value("Period", "Progesterone past"))
                .foregroundStyle(color)
                .accessibilityLabel("Progesterone")
                .accessibilityValue(Text(
                    "\(point.nanogramsPerMilliliter, format: .number.precision(.fractionLength(2))) ng/mL"
                ))
        }
        ForEach(points.filter { $0.timestamp >= now }, id: \.timestamp) { point in
            LineMark(x: .value("Time", point.timestamp),
                     y: .value("Progesterone axis position",
                               scale.chartValue(for: point.nanogramsPerMilliliter)),
                     series: .value("Period", "Progesterone projected"))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineCap: .round, dash: [1, 5]))
                .accessibilityLabel("Projected progesterone")
                .accessibilityValue(Text(
                    "\(point.nanogramsPerMilliliter, format: .number.precision(.fractionLength(2))) ng/mL"
                ))
        }
    }
}
