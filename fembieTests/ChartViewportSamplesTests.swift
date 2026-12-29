import Foundation
import Testing
@testable import fembie

struct ChartViewportSamplesTests {
    @Test func includesAdjacentSamplesAndSupportsDomainEdges() {
        let origin = Date(timeIntervalSince1970: 0)
        let dates = (0...10).map { origin.addingTimeInterval(Double($0) * 100) }
        let middle = chartSamplesInViewport(dates, from: dates[3], to: dates[5], timestamp: { $0 })
        #expect(Array(middle) == Array(dates[2...6]))
        let before = chartSamplesInViewport(dates, from: origin.addingTimeInterval(-200),
                                            to: origin.addingTimeInterval(-100), timestamp: { $0 })
        #expect(Array(before) == [dates[0]])
        let after = chartSamplesInViewport(dates, from: dates[10].addingTimeInterval(100),
                                           to: dates[10].addingTimeInterval(200), timestamp: { $0 })
        #expect(Array(after) == [dates[10]])
    }

    @Test func retainsBothEndpointsOfSegmentCrossingEmptyWindow() {
        let dates = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 100)]
        let samples = chartSamplesInViewport(dates, from: Date(timeIntervalSince1970: 20),
                                             to: Date(timeIntervalSince1970: 80), timestamp: { $0 })
        #expect(Array(samples) == dates)
        #expect(chartSamplesInViewport([Date](), from: dates[0], to: dates[1], timestamp: { $0 }).isEmpty)
    }
}
