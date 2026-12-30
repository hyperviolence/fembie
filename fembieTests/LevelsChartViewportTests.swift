import Foundation
import Testing
@testable import fembie

@MainActor
struct LevelsChartViewportTests {
    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func defaultWindowAndBounds() {
        let model = viewport()
        #expect(model.visibleDuration == 7 * day)
        #expect(model.leadingDate == now.addingTimeInterval(-3.5 * day))
        #expect(model.trailingDate == now.addingTimeInterval(3.5 * day))
        #expect(model.minimumDuration == day)
        #expect(model.maximumDuration == 30 * day)
    }

    @Test func cumulativeGestureUsesInitialWindow() {
        let model = viewport()
        model.magnify(2)
        #expect(model.visibleDuration == 3.5 * day)
        model.magnify(4)
        #expect(model.visibleDuration == 1.75 * day)
        #expect(model.leadingDate.addingTimeInterval(model.visibleDuration / 2) == now)
    }

    @Test func endingGestureAndPanningEstablishesNewAnchor() {
        let model = viewport()
        model.magnify(2)
        model.endMagnification()
        model.scroll(to: now.addingTimeInterval(10 * day))
        let center = model.leadingDate.addingTimeInterval(model.visibleDuration / 2)
        model.magnify(2)
        #expect(model.visibleDuration == 1.75 * day)
        #expect(model.leadingDate.addingTimeInterval(model.visibleDuration / 2) == center)
    }

    @Test func reversingGestureAfterHittingLimitDoesNotDrift() {
        let model = viewport()
        model.magnify(100)
        #expect(model.visibleDuration == day)
        #expect(!model.canZoomIn)
        model.magnify(0.5)
        #expect(model.visibleDuration == 14 * day)
        #expect(model.leadingDate.addingTimeInterval(model.visibleDuration / 2) == now)
    }

    @Test func tinyAndHugePositiveScalesStayBounded() {
        let model = viewport()
        model.magnify(.leastNonzeroMagnitude)
        #expect(model.visibleDuration == 30 * day)
        model.magnify(.greatestFiniteMagnitude)
        #expect(model.visibleDuration == day)
        #expect(model.leadingDate.timeIntervalSinceReferenceDate.isFinite)
    }

    @Test func invalidScalesDoNotChangeOrBeginGesture() {
        let model = viewport()
        for value in [Double.nan, .infinity, -.infinity, 0, -1] { model.magnify(value) }
        #expect(model.visibleDuration == 7 * day)
        model.scroll(to: now)
        model.magnify(2)
        #expect(model.leadingDate == now.addingTimeInterval(1.75 * day))
    }

    @Test func scrollClampsBothEdgesAndRejectsNonfiniteDate() {
        let model = viewport()
        model.scroll(to: .distantPast)
        #expect(model.leadingDate == model.domain.lowerBound)
        model.scroll(to: .distantFuture)
        #expect(model.trailingDate == model.domain.upperBound)
        let previous = model.leadingDate
        model.scroll(to: Date(timeIntervalSinceReferenceDate: .nan))
        #expect(model.leadingDate == previous)
    }

    @Test func zoomAtDomainEdgesRemainsInsideDomain() {
        let model = viewport()
        model.scroll(to: model.domain.lowerBound)
        model.zoomOut()
        #expect(model.leadingDate == model.domain.lowerBound)
        model.scroll(to: model.domain.upperBound)
        model.zoomOut()
        #expect(model.trailingDate == model.domain.upperBound)
    }

    @Test func buttonControlsUseSameCenterAndLimits() {
        let model = viewport()
        model.zoomIn()
        #expect(model.visibleDuration == 3.5 * day)
        model.zoomOut()
        #expect(model.visibleDuration == 7 * day)
        for _ in 0..<10 { model.zoomOut() }
        #expect(model.visibleDuration == 30 * day)
        #expect(!model.canZoomOut)
        for _ in 0..<10 { model.zoomIn() }
        #expect(model.visibleDuration == day)
        #expect(!model.canZoomIn)
    }

    @Test func resetClearsGestureAndRestoresNowWindow() {
        let model = viewport()
        model.magnify(2)
        model.scroll(to: now.addingTimeInterval(20 * day))
        model.reset()
        #expect(model.visibleDuration == 7 * day)
        #expect(model.leadingDate == now.addingTimeInterval(-3.5 * day))
        model.magnify(2)
        #expect(model.visibleDuration == 3.5 * day)
    }

    @Test func shortDomainClampsDefaultAndMaximum() {
        let model = LevelsChartViewport(now: now)
        model.configure(dates: [now, now.addingTimeInterval(2 * day)], now: now)
        #expect(model.visibleDuration == 2 * day)
        #expect(!model.canZoomOut)
        model.zoomIn()
        #expect(model.visibleDuration == day)
        #expect(!model.canZoomIn)
    }

    @Test func subdayDomainNeverExpandsBeyondData() {
        let model = LevelsChartViewport(now: now)
        model.configure(dates: [now, now.addingTimeInterval(3_600)], now: now)
        #expect(model.visibleDuration == 3_600)
        #expect(!model.canZoomIn && !model.canZoomOut)
        model.magnify(2)
        #expect(model.leadingDate == now)
        #expect(model.trailingDate == now.addingTimeInterval(3_600))
    }

    @Test func domainIncludesNowAndUnorderedEndpoints() {
        let model = LevelsChartViewport(now: now)
        let start = now.addingTimeInterval(-20 * day)
        model.configure(dates: [now.addingTimeInterval(-5 * day), start], now: now)
        #expect(model.domain == start...now)
        #expect(model.trailingDate == now)
    }

    @Test func changedInputDomainClearsOldPanZoomAndGesture() {
        let model = viewport()
        model.magnify(2)
        let future = now.addingTimeInterval(100 * day)
        model.configure(dates: [future, future.addingTimeInterval(40 * day)], now: future)
        #expect(model.leadingDate == future)
        #expect(model.visibleDuration == 7 * day)
        model.magnify(2)
        #expect(model.visibleDuration == 3.5 * day)
    }

    @Test func clockRefreshIncludesNowWithoutResettingExploration() {
        let model = LevelsChartViewport(now: now)
        model.configure(dates: [now.addingTimeInterval(-50 * day)], now: now)
        model.zoomIn()
        model.scroll(to: now.addingTimeInterval(-20 * day))
        let leading = model.leadingDate
        let duration = model.visibleDuration
        let nextMinute = now.addingTimeInterval(60)
        model.updateNow(nextMinute)
        #expect(model.domain.upperBound == nextMinute)
        #expect(model.referenceDate == nextMinute)
        #expect(model.leadingDate == leading)
        #expect(model.visibleDuration == duration)
        model.reset()
        #expect(model.trailingDate == nextMinute)
    }

    @Test func clockRefreshInsideDomainOnlyChangesResetTarget() {
        let model = viewport()
        let domain = model.domain
        model.updateNow(now.addingTimeInterval(day))
        #expect(model.domain == domain)
        model.reset()
        #expect(model.leadingDate == now.addingTimeInterval(-2.5 * day))
        model.updateNow(Date(timeIntervalSinceReferenceDate: .nan))
        #expect(model.referenceDate == now.addingTimeInterval(day))
    }

    @Test func shortDomainClockRefreshMaintainsDurationBounds() {
        let model = LevelsChartViewport(now: now)
        let start = now.addingTimeInterval(-3_600)
        model.configure(dates: [start], now: now)
        let nextMinute = now.addingTimeInterval(60)
        model.updateNow(nextMinute)
        #expect(model.visibleDuration == 3_660)
        #expect(model.visibleDuration == model.minimumDuration)
        #expect(model.leadingDate == start)
        #expect(model.trailingDate == nextMinute)
    }

    @Test func emptySingleAndInvalidSamplesHaveSafeFallback() {
        let model = LevelsChartViewport(now: now)
        for dates in [[], [now], [Date(timeIntervalSinceReferenceDate: .nan)]] {
            model.configure(dates: dates, now: now)
            #expect(model.visibleDuration == day)
            #expect(model.leadingDate == now.addingTimeInterval(-day / 2))
            #expect(model.domain.lowerBound < model.domain.upperBound)
        }
        model.configure(dates: [], now: Date(timeIntervalSinceReferenceDate: .infinity))
        #expect(model.visibleDuration == day)
        #expect(model.leadingDate.timeIntervalSinceReferenceDate.isFinite)
    }

    @Test func chartDomainRemainsBoundedWhileTraversingTheFullHistory() {
        let model = viewport()
        model.magnify(7)
        model.endMagnification()
        let width = model.chartDomain.upperBound.timeIntervalSince(model.chartDomain.lowerBound)
        #expect(width <= 8 * day)
        for offset in stride(from: -50, through: 89, by: 2) {
            let target = now.addingTimeInterval(Double(offset) * day)
            model.scroll(to: target)
            #expect(model.leadingDate == target)
            #expect(model.chartDomain.contains(model.leadingDate))
            #expect(model.chartDomain.contains(model.trailingDate))
            #expect(model.chartDomain.lowerBound >= model.domain.lowerBound)
            #expect(model.chartDomain.upperBound <= model.domain.upperBound)
        }
        model.scroll(to: model.domain.upperBound)
        #expect(model.trailingDate == model.domain.upperBound)
    }

    @Test func zoomingAndChangingDataKeepChartDomainValid() {
        let model = viewport()
        for _ in 0..<4 { model.zoomIn() }
        for _ in 0..<5 {
            model.zoomOut()
            #expect(model.chartDomain.contains(model.leadingDate))
            #expect(model.chartDomain.contains(model.trailingDate))
        }
        let future = now.addingTimeInterval(300 * day)
        model.configure(dates: [future, future.addingTimeInterval(2 * day)], now: future)
        #expect(model.chartDomain == model.domain)
    }

    private func viewport() -> LevelsChartViewport {
        let model = LevelsChartViewport(now: now)
        model.configure(dates: [now.addingTimeInterval(-50 * day), now.addingTimeInterval(90 * day)], now: now)
        return model
    }
}
