import SwiftUI
import EstradiolPK

struct LevelsChartDetailView: View {
    @Environment(CheckInViewModel.self) private var checkInModel
    let input: LevelsPredictionInput
    let now: Date
    let kind: LevelsChartKind
    @State private var model = LevelsViewModel()
    @State private var selectedDate: Date?
    @State private var viewport: LevelsChartViewport
    @State private var wellbeingFilter = WellbeingChartFilter()
    @State private var mapsWellbeing: Bool

    init(input: LevelsPredictionInput, now: Date, kind: LevelsChartKind, showWellbeing: Bool) {
        self.input = input
        self.now = now
        self.kind = kind
        _mapsWellbeing = State(initialValue: showWellbeing)
        _viewport = State(initialValue: LevelsChartViewport(now: now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                if kind == .progesterone ? !model.progesteronePoints.isEmpty : !model.points.isEmpty {
                    if kind == .progesterone {
                        ProgesteroneLevelsChart(points: model.renderedProgesteronePoints, now: now,
                            showWellbeing: mapsWellbeing, wellbeing: checkInModel.checkIns,
                            wellbeingFilter: wellbeingFilter, viewport: viewport,
                            selectedPoint: model.selectedProgesterone, selectedDate: $selectedDate)
                    } else {
                        LevelsChart(points: model.renderedPoints, now: now,
                            showsRateOfChange: kind == .estradiolRateOfChange,
                            showWellbeing: mapsWellbeing, wellbeing: checkInModel.checkIns,
                            wellbeingFilter: wellbeingFilter, viewport: viewport,
                            selectedPoint: model.selectedPoint, selectedDate: $selectedDate)
                    }
                    LevelsChartZoomControls(viewport: viewport)
                    LevelsWellbeingMappingControl(isEnabled: $mapsWellbeing)
                    if mapsWellbeing {
                        WellbeingMarkerFilterMenu(filter: $wellbeingFilter,
                            customSeries: CustomWellbeingChartSeries.make(from: checkInModel.checkIns))
                    }
                    if kind == .progesterone {
                        ProgesteroneModelNotice()
                    } else if let calibrationMessage = model.calibrationMessage {
                        Text(calibrationMessage).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("""
                    Pinch to zoom the time scale, or use the zoom buttons. \
                    Swipe horizontally to explore the estimate.
                    """)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if model.isLoading {
                    ProgressView("Calculating extended estimate")
                } else {
                    ContentUnavailableView("No estimate available", systemImage: "chart.xyaxis.line",
                        description: Text(kind == .progesterone
                            ? model.progesteroneMessage ?? "No progesterone estimate is available."
                            : model.message ?? "No estradiol estimate is available."))
                }
            }
            .padding()
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: input) {
            await model.refresh(input: kind.input(from: input), now: now, horizon: .detail)
            guard !Task.isCancelled else { return }
            let dates = kind == .progesterone
                ? model.renderedProgesteronePoints.map(\.timestamp) : model.renderedPoints.map(\.timestamp)
            viewport.configure(dates: dates, now: viewport.referenceDate)
        }
        .task { await checkInModel.loadCheckIns() }
        .onChange(of: selectedDate) { _, value in model.selectPoint(nearestTo: value) }
        .onChange(of: now) { _, value in viewport.updateNow(value) }
    }
}
