import SwiftUI
import Charts

struct ProgesteroneLevelsChart: View {
    let points: [ProgesteronePoint]
    let now: Date
    var showWellbeing = false
    var wellbeing: [CheckIn] = []
    var wellbeingFilter = WellbeingChartFilter()
    var viewport: LevelsChartViewport?
    var selectedPoint: ProgesteronePoint?
    var selectedDate: Binding<Date?>?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let color: Color = colorScheme == .dark ? .white : .black
        let domain = ProgesteroneChartDomain(points: points)
        let visiblePoints = viewport.map { viewport in
            chartSamplesInViewport(points, from: viewport.leadingDate.addingTimeInterval(-viewport.visibleDuration),
                                   to: viewport.trailingDate.addingTimeInterval(viewport.visibleDuration),
                                   timestamp: \.timestamp)
        } ?? points[...]
        VStack(alignment: .leading) {
            Chart {
                ProgesteroneChartMarks(points: Array(visiblePoints), now: now, color: color)
                if let selectedPoint {
                    RuleMark(x: .value("Selected time", selectedPoint.timestamp))
                        .foregroundStyle(.secondary)
                    PointMark(x: .value("Time", selectedPoint.timestamp),
                              y: .value("Progesterone (ng/mL)", selectedPoint.nanogramsPerMilliliter))
                        .foregroundStyle(color)
                }
                RuleMark(x: .value("Now", now)).foregroundStyle(.secondary)
            }
            .chartYScale(domain: 0...domain.upperBound)
            .chartYAxis {
                AxisMarks(values: domain.axisValues) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let concentration = value.as(Double.self) {
                            if domain.upperBound > 1_000_000 {
                                Text(concentration, format: .number.notation(.scientific))
                            } else {
                                Text(concentration, format: .number.precision(.fractionLength(0...2)))
                            }
                        }
                    }
                }
            }
            .chartYAxisLabel("ng/mL")
            .modifier(LevelsChartWellbeingModifier(isEnabled: showWellbeing, checkIns: wellbeing,
                                                  filter: wellbeingFilter))
            .modifier(LevelsChartScrollingModifier(viewport: viewport))
            .modifier(LevelsChartSelectionModifier(selection: selectedDate))
            .frame(minHeight: 220)
            .accessibilityLabel("Estimated progesterone levels in ng/mL")
            .accessibilityValue("Dashed line shows projected levels. Wellbeing uses its own zero to ten scale.")
            if let selectedPoint {
                VStack(alignment: .leading) {
                    Text(selectedPoint.timestamp, format: .dateTime.month().day().year().hour().minute())
                    let concentration = selectedPoint.nanogramsPerMilliliter
                    Text("P4 \(concentration, format: .number.precision(.fractionLength(2))) ng/mL")
                }
                .font(.caption)
            }
            if showWellbeing {
                LevelsWellbeingLegend(kind: .progesterone,
                                      customSeries: CustomWellbeingChartSeries.make(from: wellbeing),
                                      filter: wellbeingFilter)
            }
        }
    }
}
