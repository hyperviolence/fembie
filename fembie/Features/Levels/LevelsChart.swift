import SwiftUI
import Charts
import EstradiolPK

struct LevelsChart: View {
    let points: [PredictionPoint]
    let now: Date
    var progesterone: [ProgesteronePoint] = []
    var selectedProgesterone: ProgesteronePoint?
    @Environment(\.colorScheme) private var colorScheme
    var showsRateOfChange = false
    var showWellbeing = false
    var wellbeing: [CheckIn] = []
    var wellbeingFilter = WellbeingChartFilter()
    var isScrollable = false
    var selectedPoint: PredictionPoint? = nil
    var selectedDate: Binding<Date?>? = nil

    var body: some View {
        let visibleProgesterone = showsRateOfChange ? [] : progesterone
        let scale = ProgesteroneChartScale(estradiol: points, progesterone: visibleProgesterone)
        let progesteroneColor: Color = colorScheme == .dark ? .white : .black
        VStack(alignment: .leading) {
            Chart {
                ProgesteroneChartMarks(points: visibleProgesterone, now: now, scale: scale, color: progesteroneColor)
                if showsRateOfChange {
                    ForEach(points.filter { $0.timestamp <= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.rateOfChangePicogramsPerMilliliterPerHour),
                            series: .value("Period", "Past")
                        )
                        .foregroundStyle(.tint)
                    }

                    ForEach(points.filter { $0.timestamp >= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.rateOfChangePicogramsPerMilliliterPerHour),
                            series: .value("Period", "Projected")
                        )
                        .foregroundStyle(.tint)
                        .lineStyle(StrokeStyle(lineCap: .round, dash: [1, 5]))
                    }
                } else {
                    ForEach(points.filter { $0.timestamp <= now }, id: \.timestamp) { point in
                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("Value", point.estradiolPicogramsPerMilliliter),
                            series: .value("Period", "Past")
                        )
                        .foregroundStyle(.tint)
                    }

                    ForEach(points.filter { $0.timestamp >= now }, id: \.timestamp) { point in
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
                if !showsRateOfChange, let selectedProgesterone {
                    RuleMark(x: .value("Selected time", selectedProgesterone.timestamp))
                        .foregroundStyle(.secondary)
                    PointMark(x: .value("Time", selectedProgesterone.timestamp),
                              y: .value("Progesterone axis position",
                                        scale.chartValue(for: selectedProgesterone.nanogramsPerMilliliter)))
                        .foregroundStyle(progesteroneColor)
                        .annotation(position: .bottom, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            VStack {
                                Text(selectedProgesterone.timestamp,
                                     format: .dateTime.month().day().hour().minute())
                                let concentration = selectedProgesterone.nanogramsPerMilliliter
                                Text("P4 \(concentration, format: .number.precision(.fractionLength(2))) ng/mL")
                            }
                            .font(.caption)
                        }
                        .accessibilityLabel("Selected progesterone")
                        .accessibilityValue("\(selectedProgesterone.nanogramsPerMilliliter.formatted(.number)) ng/mL")
                }
                RuleMark(x: .value("Now", now))
                    .foregroundStyle(.secondary)
            }
            .chartOverlay { proxy in
                if showWellbeing {
                    GeometryReader { geometry in
                        if let plotAnchor = proxy.plotFrame,
                           let containerAnchor = proxy.plotContainerFrame {
                            let plotFrame = geometry[plotAnchor]
                            let containerFrame = geometry[containerAnchor]
                            let visibleStartX = containerFrame.minX - plotFrame.minX
                            let visibleEndX = containerFrame.maxX - plotFrame.minX
                            if let start = proxy.value(atX: visibleStartX, as: Date.self),
                               let end = proxy.value(atX: visibleEndX, as: Date.self),
                               start < end {
                                WellbeingOverlayChart(checkIns: wellbeing, dateRange: start...end, filter: wellbeingFilter)
                                    .frame(width: containerFrame.width, height: containerFrame.height)
                                    .position(x: containerFrame.midX, y: containerFrame.midY)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
            .modifier(ProgesteroneChartScaleModifier(scale: scale, isEnabled: !visibleProgesterone.isEmpty,
                                                   showsEstradiol: !points.isEmpty))
            .chartYAxisLabel(showsRateOfChange ? "pg/mL/hour" : (points.isEmpty ? "" : "E2 · pg/mL"),
                             position: .leading)
            .modifier(LevelsChartScrollingModifier(isEnabled: isScrollable, now: now))
            .modifier(LevelsChartSelectionModifier(selection: selectedDate))
            .frame(minHeight: 220)
            .accessibilityLabel(showsRateOfChange ? "Estimated estradiol rate of change"
                                 : "Estimated hormone levels; estradiol in pg/mL, progesterone in ng/mL")
            .accessibilityValue("Past fourteen days and next fourteen days. Dashed line shows projected levels.")
            if !visibleProgesterone.isEmpty {
                HStack {
                    if !points.isEmpty {
                        Label("Estradiol · left axis", systemImage: "line.diagonal").foregroundStyle(.tint)
                    }
                    Label("Progesterone · right axis", systemImage: "line.diagonal").foregroundStyle(progesteroneColor)
                }
                .font(.caption)
            }
            if showWellbeing {
                LevelsWellbeingLegend(showsRateOfChange: showsRateOfChange,
                                      customSeries: CustomWellbeingChartSeries.make(from: wellbeing),
                                      filter: wellbeingFilter)
            }
        }
    }
}

private struct LevelsChartScrollingModifier: ViewModifier {
    let isEnabled: Bool
    let now: Date

    private let visibleDuration: TimeInterval = 7 * 86_400

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: visibleDuration)
                .chartScrollPosition(initialX: now.addingTimeInterval(-visibleDuration / 2))
        } else {
            content
        }
    }
}

private struct LevelsChartSelectionModifier: ViewModifier {
    let selection: Binding<Date?>?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let selection {
            content.chartXSelection(value: selection)
        } else {
            content
        }
    }
}
