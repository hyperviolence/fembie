import SwiftUI

struct StashCoverageLabel: View {
    @Environment(StashViewModel.self) private var model
    let regimen: Regimen

    var body: some View {
        if regimen.isEffective(at: model.now) {
            if model.hasStarted, let coverage = model.forecast.coverage[regimen.id] {
                Text(coverage.description(now: model.now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Add stock in Stash for estimated coverage.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
