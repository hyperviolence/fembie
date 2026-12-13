import SwiftUI
import Charts

struct LevelsChartScrollingModifier: ViewModifier {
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
