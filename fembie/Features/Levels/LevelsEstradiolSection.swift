import SwiftUI
import EstradiolPK

struct LevelsEstradiolSection: View {
    let model: LevelsViewModel
    let showWellbeing: Bool
    let checkIns: [CheckIn]
    let loadError: String?
    let calibrationEnabled: Bool

    var body: some View {
        Section("Estimated estradiol") {
            if let current = model.current {
                LabeledContent("Estradiol now · pg/mL") {
                    Text(current.estradiolPicogramsPerMilliliter, format: .number.precision(.fractionLength(0)))
                }
                NavigationLink(value: LevelsChartKind.estradiol) {
                    LevelsChart(points: model.points, now: current.timestamp,
                                showWellbeing: showWellbeing, wellbeing: checkIns)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a scrollable estradiol chart")
                Text("""
                    Dashed line: projection assuming future doses are taken as scheduled. \
                    This is a rough estimation: DO NOT take as medical advice.
                    """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if calibrationEnabled {
                    Text(model.calibrationMessage ?? "Updating calibration…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let message = model.message { Text(message).foregroundStyle(.secondary) }
            } else if model.isLoading {
                ProgressView("Calculating estimates")
            } else {
                ContentUnavailableView("No estradiol estimate yet", systemImage: "chart.xyaxis.line",
                    description: Text(loadError ?? model.message
                        ?? "Save an estradiol regimen to see estimated levels."))
            }
        }
    }
}
