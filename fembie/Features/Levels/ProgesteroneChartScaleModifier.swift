import SwiftUI
import Charts

struct ProgesteroneChartScaleModifier: ViewModifier {
    let scale: ProgesteroneChartScale
    let isEnabled: Bool
    let showsEstradiol: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .chartYScale(domain: 0...scale.estradiolUpperBound)
                .chartYAxis {
                    if showsEstradiol {
                        AxisMarks(position: .leading)
                    }
                    AxisMarks(position: .trailing, values: scale.axisValues) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let coordinate = value.as(Double.self) {
                                Text(scale.progesteroneValue(at: coordinate),
                                     format: .number.precision(.fractionLength(0...2)))
                            }
                        }
                    }
                }
                .chartYAxisLabel("P4 · ng/mL", position: .trailing)
        } else {
            content
        }
    }
}
