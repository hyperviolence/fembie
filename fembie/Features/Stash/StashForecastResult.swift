import Foundation

nonisolated struct StashForecastResult: Sendable {
    var current: StashAllocation
    var evaluatedAt: Date?
    var incompatibleProducts: Set<StashProduct> = []
    var coverage: [UUID: StashCoverage] = [:]
    var firstUncoveredByProduct: [StashProduct: Date] = [:]
}
