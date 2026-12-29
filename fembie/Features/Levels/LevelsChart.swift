import SwiftUI
import Charts
import EstradiolPK

struct LevelsChart: View {
    let points: [PredictionPoint]
    let now: Date
    var showsRateOfChange = false
    var showWellbeing = false
    var wellbeing: [CheckIn] = []
    var wellbeingFilter = WellbeingChartFilter()
    var viewport: LevelsChartViewport?
    var selectedPoint: PredictionPoint? = nil
    var selectedDate: Binding<Date?>? = nil

    var body: some View {
        let visiblePoints = viewport.map { viewport in
            chartSamplesInViewport(points, from: viewport.leadingDate.addingTimeInterval(-viewport.visibleDuration),
                                   to: viewport.trailingDate.addingTimeInterval(viewport.visibleDuration),
                                   timestamp: \.timestamp)
        } ?? points[...]
        let values = viewport == nil ? [] : points.map {
            showsRateOfChange ? $0.rateOfChangePicogramsPerMilliliterPerHour : $0.estradiolPicogramsPerMilliliter
        }
        VStack(alignment: .leading) {
            Chart {
                if let minimum = values.min(), let maximum = values.max() {
                    RuleMark(y: .value("Minimum", minimum)).opacity(0)
                    RuleMark(y: .value("Maximum", maximum)).opacity(0)
                }
                if showsRateOfChange {
                    ForEach(visiblePoints.filter { $0.timestamp <= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.rateOfChangePicogramsPerMilliliterPerHour),
                            series: .value("Period", "Past")
                        )
                        .foregroundStyle(.tint)
                    }

                    ForEach(visiblePoints.filter { $0.timestamp >= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.rateOfChangePicogramsPerMilliliterPerHour),
                            series: .value("Period", "Projected")
                        )
                        .foregroundStyle(.tint)
                        .lineStyle(StrokeStyle(lineCap: .round, dash: [1, 5]))
                    }
                } else {
                    ForEach(visiblePoints.filter { $0.timestamp <= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.estradiolPicogramsPerMilliliter),
                            series: .value("Period", "Past")
                        )
                        .foregroundStyle(.tint)
                    }

                    ForEach(visiblePoints.filter { $0.timestamp >= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.estradiolPicogramsPerMilliliter),
                            series: .value("Period", "Projected")
                        )
                        .foregroundStyle(.tint)
                        .lineStyle(StrokeStyle(lineCap: .round, dash: [1, 5]))
                    }
                }

                if let currentPoint = points.first(where: { $0.timestamp == now }),
                   selectedPoint == nil {
                    PointMark(
                        x: .value("Time", currentPoint.timestamp),
                        y: .value(
                            "Value",
                            showsRateOfChange
                                ? currentPoint.rateOfChangePicogramsPerMilliliterPerHour
                                : currentPoint.estradiolPicogramsPerMilliliter
                        )
                    )
                    .symbol {
                        PulsingPoint()
                    }
                }
                if let selectedPoint {
                    let selectedValue = showsRateOfChange
                        ? selectedPoint.rateOfChangePicogramsPerMilliliterPerHour
                        : selectedPoint.estradiolPicogramsPerMilliliter
                    RuleMark(x: .value("Selected time", selectedPoint.timestamp))
                        .foregroundStyle(.secondary)
                    PointMark(
                        x: .value("Selected time", selectedPoint.timestamp),
                        y: .value("Selected value", selectedValue)
                    )
                    .symbol {
                        PulsingPoint()
                    }
                    .annotation(
                        position: .top,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        VStack {
                            Text(selectedPoint.timestamp, format: .dateTime.month().day().year().hour().minute())
                            if showsRateOfChange {
                                Text("\(selectedValue, format: .number.precision(.fractionLength(1))) pg/mL/hour")
                                    .bold()
                            } else {
                                Text("\(selectedValue, format: .number.precision(.fractionLength(1))) pg/mL")
                                    .bold()
                            }
                        }
                        .font(.caption)
                        .padding()
                        //.background(.regularMaterial, in: .rect(cornerRadius: 8))
                    }
                }
                RuleMark(x: .value("Now", now))
                    .foregroundStyle(.secondary)
            }
            .modifier(LevelsChartWellbeingModifier(isEnabled: showWellbeing, checkIns: wellbeing,
                                                    filter: wellbeingFilter))
            .chartYAxisLabel(showsRateOfChange ? "pg/mL/hour" : "pg/mL")
            .modifier(LevelsChartScrollingModifier(viewport: viewport))
            .modifier(LevelsChartSelectionModifier(selection: selectedDate))
            .frame(minHeight: 220)
            .accessibilityLabel(showsRateOfChange ? "Estimated estradiol rate of change"
                                 : "Estimated estradiol levels")
            .accessibilityValue(viewport == nil
                ? "Past fourteen days and next fourteen days. Dashed line shows projected levels."
                : "Pinch to zoom or use the zoom controls. Dashed line shows projected levels.")
            if showWellbeing {
                LevelsWellbeingLegend(kind: showsRateOfChange ? .estradiolRateOfChange : .estradiol,
                                      customSeries: CustomWellbeingChartSeries.make(from: wellbeing),
                                      filter: wellbeingFilter)
            }
        }
    }
}
