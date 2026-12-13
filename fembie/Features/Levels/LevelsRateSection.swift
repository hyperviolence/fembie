import SwiftUI
import EstradiolPK

struct LevelsRateSection: View {
    let model: LevelsViewModel
    let showWellbeing: Bool
    let checkIns: [CheckIn]

    var body: some View {
        Section("Rate of change · dE2/dt") {
            if let current = model.current {
                LabeledContent("Estimated now · (pg/mL)/hour") {
                    Image(systemName: current.rateOfChangePicogramsPerMilliliterPerHour >= 0
                          ? "arrow.up" : "arrow.down")
                        .foregroundStyle(current.rateOfChangePicogramsPerMilliliterPerHour >= 0 ? .green : .red)
                        .accessibilityLabel(current.rateOfChangePicogramsPerMilliliterPerHour >= 0
                                            ? "Increasing" : "Decreasing")
                }
                NavigationLink(value: LevelsChartKind.estradiolRateOfChange) {
                    LevelsChart(points: model.points, now: current.timestamp, showsRateOfChange: true,
                                showWellbeing: showWellbeing, wellbeing: checkIns)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a scrollable estradiol rate of change chart")
            } else {
                Text("The graph appears when an estimate is available.").foregroundStyle(.secondary)
            }
        }
    }
}
