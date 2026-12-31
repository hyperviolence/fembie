import Foundation
import CoreGraphics
import SwiftUI
import Testing
@testable import fembie

@MainActor
struct WellbeingOverlayChartTests {
    @Test(arguments: [true, false]) func customMetricIsDrawnAtItsRecordedTimeAndRating(isVisible: Bool) throws {
        let start = Date(timeIntervalSince1970: 0)
        let checkIn = CheckIn(id: UUID(), recordedAt: start.addingTimeInterval(3600),
                              mood: 1, libido: 2, energy: 3,
                              customRatings: [.init(id: UUID(), label: "Sleep", lowLabel: "Poor",
                                                    highLabel: "Restful", value: 7)])
        var filter = WellbeingChartFilter()
        let metricID = try #require(checkIn.customRatings.first?.id)
        filter.setCustomMetric(id: metricID, isVisible: isVisible)
        let renderer = ImageRenderer(content:
                WellbeingOverlayChart(
                    checkIns: [checkIn], dateRange: start...start.addingTimeInterval(7200), filter: filter
                )
                .frame(width: 200, height: 100)
                .background(.white)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let series = try #require(CustomWellbeingChartSeries.make(from: [checkIn]).first)
        let color = series.color.resolve(in: EnvironmentValues())
        var matches = 0
        // A rating of 7 sits 30% down from the top of the 0–10 plot.
        for row in 27...33 {
            for column in 97...103 {
                let offset = row * context.bytesPerRow + column * 4
                if abs(Double(pixels[offset]) / 255 - Double(color.red)) < 0.08,
                   abs(Double(pixels[offset + 1]) / 255 - Double(color.green)) < 0.08,
                   abs(Double(pixels[offset + 2]) / 255 - Double(color.blue)) < 0.08 {
                    matches += 1
                }
            }
        }
        if isVisible { #expect(matches > 5) } else { #expect(matches == 0) }
    }

    @Test func checkInMarkersUseRecordedTimeInsteadOfMidnight() throws {
        let midnight = try Date("2026-10-06T00:00:00Z", strategy: .iso8601)
        let nextMidnight = midnight.addingTimeInterval(86400)
        // Both check-ins belong to the same day but occupy different positions.
        for minutes in [3 * 60 + 7, 21 * 60 + 53] {
            let recordedAt = midnight.addingTimeInterval(Double(minutes) * 60)
            let checkIn = CheckIn(id: UUID(), recordedAt: recordedAt, mood: 5, libido: 8, energy: 2)
            let renderer = ImageRenderer(content:
                WellbeingOverlayChart(checkIns: [checkIn], dateRange: midnight...nextMidnight)
                    .frame(width: 240, height: 100)
                    .background(.white)
                    .environment(\.colorScheme, .light)
            )
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let pink = Color.pink.resolve(in: EnvironmentValues())
            var markerXs: [Int] = []
            for row in 45...55 {
                for column in 0..<image.width {
                    let offset = row * context.bytesPerRow + column * 4
                    if abs(Double(pixels[offset]) / 255 - Double(pink.red)) < 0.08,
                       abs(Double(pixels[offset + 1]) / 255 - Double(pink.green)) < 0.08,
                       abs(Double(pixels[offset + 2]) / 255 - Double(pink.blue)) < 0.08 {
                        markerXs.append(column)
                    }
                }
            }
            #expect(markerXs.count > 5)
            let expectedX = Double(minutes) / (24 * 60) * Double(image.width)
            #expect(markerXs.allSatisfy { abs(Double($0) - expectedX) < 4 },
                    "Each marker must use its exact recorded timestamp within the day.")
        }
    }
}
