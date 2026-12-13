import SwiftUI
import Charts

struct LevelsChartSelectionModifier: ViewModifier {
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
