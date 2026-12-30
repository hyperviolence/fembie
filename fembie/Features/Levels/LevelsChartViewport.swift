import Foundation
import Observation

/// A bounded time window shared by detail chart scrolling, magnification and accessible controls.
@MainActor @Observable
final class LevelsChartViewport {
    private(set) var domain: ClosedRange<Date>
    private(set) var chartDomain: ClosedRange<Date>
    private(set) var leadingDate: Date
    private(set) var visibleDuration: TimeInterval
    private(set) var referenceDate: Date
    private var gestureDuration: TimeInterval?
    private var gestureCenter: Date?

    private static let day: TimeInterval = 86_400

    var minimumDuration: TimeInterval { min(Self.day, domain.upperBound.timeIntervalSince(domain.lowerBound)) }
    var maximumDuration: TimeInterval { min(30 * Self.day, domain.upperBound.timeIntervalSince(domain.lowerBound)) }
    var trailingDate: Date { leadingDate.addingTimeInterval(visibleDuration) }
    var canZoomIn: Bool { visibleDuration > minimumDuration }
    var canZoomOut: Bool { visibleDuration < maximumDuration }

    init(now: Date) {
        let reference = now.timeIntervalSinceReferenceDate.isFinite ? now : .distantPast
        referenceDate = reference
        let lower = reference.addingTimeInterval(-3.5 * Self.day)
        domain = lower...reference.addingTimeInterval(3.5 * Self.day)
        chartDomain = lower...reference.addingTimeInterval(3.5 * Self.day)
        leadingDate = lower
        visibleDuration = 7 * Self.day
    }

    /// Include the Now rule as well as sample endpoints so ended regimens remain navigable.
    func configure(dates: [Date], now: Date) {
        let validDates = (dates + [now]).filter { $0.timeIntervalSinceReferenceDate.isFinite }
        let reference = now.timeIntervalSinceReferenceDate.isFinite ? now : referenceDate
        let lower = validDates.min() ?? reference
        let upper = validDates.max() ?? reference
        let span = upper.timeIntervalSince(lower)
        domain = span > 0 && span.isFinite
            ? lower...upper
            : reference.addingTimeInterval(-Self.day / 2)...reference.addingTimeInterval(Self.day / 2)
        referenceDate = reference
        reset()
    }

    func scroll(to date: Date) {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return }
        leadingDate = clampedLeadingDate(date, duration: visibleDuration)
        updateChartDomain()
    }

    /// Clock refreshes move the Now rule and Reset target without discarding the user's exploration.
    func updateNow(_ now: Date) {
        guard now.timeIntervalSinceReferenceDate.isFinite else { return }
        let center = leadingDate.addingTimeInterval(visibleDuration / 2)
        referenceDate = now
        domain = min(domain.lowerBound, now)...max(domain.upperBound, now)
        setDuration(visibleDuration, centeredAt: center)
    }

    func magnify(_ magnification: Double) {
        guard magnification.isFinite, magnification > 0 else { return }
        if gestureDuration == nil {
            gestureDuration = visibleDuration
            gestureCenter = leadingDate.addingTimeInterval(visibleDuration / 2)
        }
        guard let gestureDuration, let gestureCenter else { return }
        setDuration(gestureDuration / magnification, centeredAt: gestureCenter)
    }

    func endMagnification() {
        gestureDuration = nil
        gestureCenter = nil
    }

    func zoomIn() { zoom(by: 0.5) }
    func zoomOut() { zoom(by: 2) }

    func reset() {
        endMagnification()
        setDuration(7 * Self.day, centeredAt: referenceDate)
    }

    private func zoom(by factor: Double) {
        endMagnification()
        setDuration(visibleDuration * factor, centeredAt: leadingDate.addingTimeInterval(visibleDuration / 2))
    }

    private func setDuration(_ duration: TimeInterval, centeredAt center: Date) {
        visibleDuration = min(max(duration, minimumDuration), maximumDuration)
        leadingDate = clampedLeadingDate(center.addingTimeInterval(-visibleDuration / 2), duration: visibleDuration)
        updateChartDomain()
    }

    /// Keep the scrollable plot bounded while retaining the full navigable data domain.
    private func updateChartDomain() {
        let chartSpan = chartDomain.upperBound.timeIntervalSince(chartDomain.lowerBound)
        let fullSpan = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let desiredSpan = min(fullSpan, visibleDuration * 8)
        let nearLeft = leadingDate < chartDomain.lowerBound.addingTimeInterval(visibleDuration)
            && chartDomain.lowerBound > domain.lowerBound
        let nearRight = trailingDate > chartDomain.upperBound.addingTimeInterval(-visibleDuration)
            && chartDomain.upperBound < domain.upperBound
        let outside = leadingDate < chartDomain.lowerBound || trailingDate > chartDomain.upperBound
        let oversized = chartSpan > desiredSpan * 1.5
        let undersized = chartSpan < min(fullSpan, visibleDuration * 4)
        guard outside || nearLeft || nearRight || oversized || undersized
                || chartDomain.lowerBound < domain.lowerBound
                || chartDomain.upperBound > domain.upperBound else { return }
        let center = leadingDate.addingTimeInterval(visibleDuration / 2)
        let lower = min(max(center.addingTimeInterval(-desiredSpan / 2), domain.lowerBound),
                        domain.upperBound.addingTimeInterval(-desiredSpan))
        chartDomain = lower...lower.addingTimeInterval(desiredSpan)
    }

    private func clampedLeadingDate(_ date: Date, duration: TimeInterval) -> Date {
        min(max(date, domain.lowerBound), domain.upperBound.addingTimeInterval(-duration))
    }
}

/// Returns visible samples plus an adjacent point on each side to keep lines continuous.
nonisolated func chartSamplesInViewport<Element>(
    _ samples: [Element], from start: Date, to end: Date, timestamp: (Element) -> Date
) -> ArraySlice<Element> {
    guard !samples.isEmpty else { return samples[...] }
    let first = samples.partitioningIndex { timestamp($0) >= start }
    let last = samples.partitioningIndex { timestamp($0) > end }
    let lower = max(0, first - 1)
    let upper = min(samples.count, max(lower + 1, last + 1))
    return samples[lower..<upper]
}

private extension Array {
    nonisolated func partitioningIndex(where predicate: (Element) -> Bool) -> Int {
        var lower = 0
        var upper = count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if predicate(self[middle]) { upper = middle } else { lower = middle + 1 }
        }
        return lower
    }
}
