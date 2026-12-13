import Foundation

nonisolated enum ProgesteroneChartSeries {
    static func downsample(_ points: [ProgesteronePoint], retaining now: Date) -> [ProgesteronePoint] {
        let pointLimit = 3_000
        guard points.count > pointLimit else { return points }
        let bucketSize = Int(ceil(Double(points.count) / Double(pointLimit / 4)))
        var indices = Set(points.indices.filter { points[$0].isDoseLandmark })
        indices.formUnion([0, points.count - 1])
        for start in stride(from: 0, to: points.count, by: bucketSize) {
            let end = min(start + bucketSize, points.count)
            let bucket = start..<end
            indices.insert(start)
            indices.insert(end - 1)
            if let minimum = bucket.min(by: { points[$0].nanogramsPerMilliliter < points[$1].nanogramsPerMilliliter }) {
                indices.insert(minimum)
            }
            if let maximum = bucket.max(by: { points[$0].nanogramsPerMilliliter < points[$1].nanogramsPerMilliliter }) {
                indices.insert(maximum)
            }
        }
        if let current = points.firstIndex(where: { $0.timestamp == now }) { indices.insert(current) }
        return indices.sorted().map { points[$0] }
    }
}
