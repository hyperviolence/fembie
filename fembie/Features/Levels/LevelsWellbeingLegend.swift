import SwiftUI

struct LevelsWellbeingLegend: View {
    var kind: LevelsChartKind = .estradiol
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var customSeries: [CustomWellbeingChartSeries] = []
    var filter = WellbeingChartFilter()

    var body: some View {
        let visibleCustomSeries = customSeries.filter { filter.showsCustomMetric(id: $0.id) }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 12) {
            layout {
                Label(kind.seriesLabel, systemImage: "line.diagonal")
                    .foregroundStyle(kind == .progesterone
                                     ? (colorScheme == .dark ? Color.white : .black) : .accentColor)
                if filter.showsMood {
                    Label("Mood", systemImage: "circle.fill")
                        .foregroundStyle(.pink)
                }
                if filter.showsLibido {
                    Label("Libido", systemImage: "square.fill")
                        .foregroundStyle(.purple)
                }
                if filter.showsEnergy {
                    Label("Energy", systemImage: "triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            ForEach(visibleCustomSeries) { series in
                Label(series.label, systemImage: "diamond.fill")
                    .foregroundStyle(series.color)
            }
        }
        .font(.caption)
    }
}
