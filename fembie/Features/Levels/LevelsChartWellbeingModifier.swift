import SwiftUI
import Charts

/// Maps recorded check-ins into each chart's own visible time frame, on an independent 0–10 scale.
struct LevelsChartWellbeingModifier: ViewModifier {
    let isEnabled: Bool
    let checkIns: [CheckIn]
    let filter: WellbeingChartFilter

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            if isEnabled {
                GeometryReader { geometry in
                    if let plotAnchor = proxy.plotFrame,
                       let containerAnchor = proxy.plotContainerFrame {
                        let plotFrame = geometry[plotAnchor]
                        let containerFrame = geometry[containerAnchor]
                        let startX = containerFrame.minX - plotFrame.minX
                        let endX = containerFrame.maxX - plotFrame.minX
                        if let start = proxy.value(atX: startX, as: Date.self),
                           let end = proxy.value(atX: endX, as: Date.self), start < end {
                            WellbeingOverlayChart(checkIns: checkIns, dateRange: start...end, filter: filter)
                                .frame(width: containerFrame.width, height: containerFrame.height)
                                .position(x: containerFrame.midX, y: containerFrame.midY)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
    }
}
