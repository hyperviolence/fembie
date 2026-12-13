import SwiftUI

struct LevelsProgesteroneSection: View {
    let model: LevelsViewModel
    let showWellbeing: Bool
    let checkIns: [CheckIn]

    var body: some View {
        Section("Estimated progesterone") {
            if let current = model.currentProgesterone {
                LabeledContent("Progesterone now · ng/mL") {
                    Text(current.nanogramsPerMilliliter, format: .number.precision(.fractionLength(2)))
                }
                NavigationLink(value: LevelsChartKind.progesterone) {
                    ProgesteroneLevelsChart(points: model.renderedProgesteronePoints, now: current.timestamp,
                                            showWellbeing: showWellbeing, wellbeing: checkIns)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a scrollable progesterone chart")
                ProgesteroneModelNotice()
            } else if model.isLoading {
                ProgressView("Calculating progesterone estimates")
            } else {
                ContentUnavailableView("No progesterone estimate yet", systemImage: "chart.xyaxis.line",
                    description: Text(model.progesteroneMessage
                        ?? "Save an oral progesterone regimen to see estimated levels."))
            }
            if model.currentProgesterone != nil, let message = model.progesteroneMessage {
                Text(message).foregroundStyle(.secondary)
            }
        }
    }
}
