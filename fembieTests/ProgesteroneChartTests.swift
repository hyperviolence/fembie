import Foundation
import CoreGraphics
import SwiftUI
import Testing
@testable import fembie

@MainActor
struct ProgesteroneChartTests {
    private let start = Date(timeIntervalSince1970: 1_791_244_800)

    @Test func nativeDomainKeepsNanogramsAndFiniteBounds() {
        let point = ProgesteronePoint(timestamp: start, nanogramsPerMilliliter: 1.5)
        #expect(abs(ProgesteroneChartDomain(points: [point]).upperBound - 1.65) < 1e-12)
        #expect(point.nanogramsPerMilliliter == 1.5)
        #expect(ProgesteroneChartDomain(points: []).upperBound > 0)
        let extreme = ProgesteronePoint(timestamp: start, nanogramsPerMilliliter: .greatestFiniteMagnitude)
        #expect(ProgesteroneChartDomain(points: [extreme]).upperBound.isFinite)
        let ticks = ProgesteroneChartDomain(points: [extreme]).axisValues
        #expect(ticks.allSatisfy { $0.isFinite })
        #expect(ticks.first == 0)
        #expect(ticks.last == Double.greatestFiniteMagnitude)
    }

    @Test func extremeFiniteNativeAxisStillRenders() throws {
        let image = try render(level: .greatestFiniteMagnitude, checkIns: [])
        #expect(image.width == 420)
        #expect(image.height == 320)
    }

    @Test func wellbeingKeepsIndependentScaleAtLowAndHighProgesterone() throws {
        let checkIns = [0.0, 24.0].map { hours in
            CheckIn(id: UUID(), recordedAt: start.addingTimeInterval(hours * 3_600), mood: 5, libido: 8, energy: 2)
        }
        for concentration in [1.5, 15_000] {
            let image = try render(level: concentration, checkIns: checkIns)
            for (color, band) in [(Color.purple, 0.1...0.35), (.pink, 0.3...0.6), (.orange, 0.55...0.8)] {
                let pixels = try locations(in: image, matching: color)
                let matches = pixels.filter {
                    band.contains($0.y / Double(image.height)) && $0.x > 140 && $0.x < 280
                }
                #expect(matches.count > 50, "Wellbeing retains its own 0–10 scale at \(concentration) ng/mL.")
            }
        }
    }

    @Test func mappingOffRemovesMarkersAndFiltersOnlySelectedMetric() throws {
        let metricID = UUID()
        let checkIn = CheckIn(id: UUID(), recordedAt: start.addingTimeInterval(12 * 3_600),
                              mood: 5, libido: 8, energy: 2,
                              customRatings: [.init(id: metricID, label: "Sleep", lowLabel: "Poor",
                                                    highLabel: "Restful", value: 7)])
        let custom = try #require(CustomWellbeingChartSeries.make(from: [checkIn]).first)
        let enabled = try render(checkIns: [checkIn])
        #expect(try locations(in: enabled, matching: .pink).count > 5)
        #expect(try locations(in: enabled, matching: custom.color).count > 5)
        let disabled = try render(showWellbeing: false, checkIns: [checkIn])
        #expect(try locations(in: disabled, matching: .pink).isEmpty)
        #expect(try locations(in: disabled, matching: custom.color).isEmpty)
        var filter = WellbeingChartFilter()
        filter.setCustomMetric(id: metricID, isVisible: false)
        let filtered = try render(checkIns: [checkIn], filter: filter)
        #expect(try locations(in: filtered, matching: custom.color).isEmpty)
        #expect(try locations(in: filtered, matching: .pink).count > 5)
    }

    @Test func p4PlotMapsExactRecordedTimesUsingItsOwnFrame() throws {
        // Calibrate the native plot frame without relying on fixed axis-label widths.
        let left = try moodX(at: 6 * 3_600)
        let right = try moodX(at: 18 * 3_600)
        #expect(right - left > 100)
        for minutes in [3 * 60 + 7, 21 * 60 + 53] {
            let hours = Double(minutes) / 60
            let expected = left + (hours - 6) / 12 * (right - left)
            let actual = try moodX(at: Double(minutes) * 60)
            #expect(abs(actual - expected) < 3, "P4 overlays use recorded time, not midnight.")
        }
    }

    private func moodX(at offset: TimeInterval) throws -> Double {
        let checkIn = CheckIn(id: UUID(), recordedAt: start.addingTimeInterval(offset), mood: 5, libido: 8, energy: 2)
        var filter = WellbeingChartFilter()
        filter.showsLibido = false
        filter.showsEnergy = false
        let image = try render(checkIns: [checkIn], filter: filter)
        let matches = try locations(in: image, matching: .pink)
        #expect(matches.count > 5)
        return matches.reduce(0) { $0 + $1.x } / Double(max(1, matches.count))
    }

    private func render(level: Double = 1.5, showWellbeing: Bool = true,
                        checkIns: [CheckIn], filter: WellbeingChartFilter = .init()) throws -> CGImage {
        let end = start.addingTimeInterval(86_400)
        let points = [ProgesteronePoint(timestamp: start, nanogramsPerMilliliter: level),
                      ProgesteronePoint(timestamp: end, nanogramsPerMilliliter: level)]
        let renderer = ImageRenderer(content:
            ProgesteroneLevelsChart(points: points, now: start.addingTimeInterval(43_200),
                                    showWellbeing: showWellbeing, wellbeing: checkIns, wellbeingFilter: filter)
                .frame(width: 420, height: 320)
                .background(.white)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }

    private func locations(in image: CGImage, matching color: Color) throws -> [CGPoint] {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let resolved = color.resolve(in: EnvironmentValues())
        var result: [CGPoint] = []
        // Exclude the legend; only inspect data marks in the chart's plotting area.
        for row in 0..<Int(Double(image.height) * 0.78) {
            for column in 0..<image.width {
                let offset = row * context.bytesPerRow + column * 4
                if abs(Double(pixels[offset]) / 255 - Double(resolved.red)) < 0.08,
                   abs(Double(pixels[offset + 1]) / 255 - Double(resolved.green)) < 0.08,
                   abs(Double(pixels[offset + 2]) / 255 - Double(resolved.blue)) < 0.08 {
                    result.append(CGPoint(x: column, y: row))
                }
            }
        }
        return result
    }
}
