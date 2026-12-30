import SwiftUI
import Charts

struct LevelsChartScrollingModifier: ViewModifier {
    let viewport: LevelsChartViewport?
    @GestureState private var isMagnifying = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if let viewport {
            content
                .chartXScale(domain: viewport.chartDomain)
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: viewport.visibleDuration)
                .chartScrollPosition(x: Binding(get: { viewport.leadingDate }, set: { viewport.scroll(to: $0) }))
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($isMagnifying) { _, state, _ in state = true }
                        .onChanged { viewport.magnify(Double($0.magnification)) }
                        .onEnded { _ in viewport.endMagnification() }
                )
                .onChange(of: isMagnifying) { _, active in
                    if !active { viewport.endMagnification() }
                }
                .onDisappear { viewport.endMagnification() }
                .accessibilityIdentifier("detail-levels-chart")
        } else {
            content
        }
    }
}
