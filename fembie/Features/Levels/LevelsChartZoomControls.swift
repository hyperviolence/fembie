import SwiftUI

struct LevelsChartZoomControls: View {
    let viewport: LevelsChartViewport

    var body: some View {
        let days = viewport.visibleDuration / 86_400
        let dateFormat = Date.FormatStyle.dateTime.month().day().year().hour().minute()
        VStack(alignment: .leading) {
            HStack {
                Button("Zoom in", systemImage: "plus.magnifyingglass", action: viewport.zoomIn)
                    .labelStyle(.iconOnly)
                    .disabled(!viewport.canZoomIn)
                Button("Zoom out", systemImage: "minus.magnifyingglass", action: viewport.zoomOut)
                    .labelStyle(.iconOnly)
                    .disabled(!viewport.canZoomOut)
                Button("Reset zoom", systemImage: "arrow.counterclockwise", action: viewport.reset)
            }
            .buttonStyle(.bordered)
            Text("Visible window: \(days, format: .number.precision(.fractionLength(0...1))) days")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Visible time range")
                .accessibilityValue(Text("""
                \(days, format: .number.precision(.fractionLength(0...1))) days, \
                \(viewport.leadingDate, format: dateFormat) to \(viewport.trailingDate, format: dateFormat)
                """))
                .accessibilityIdentifier("chart-visible-time-range")
        }
    }
}
