import Foundation

nonisolated struct StashAllocation: Equatable, Sendable {
    var remaining: [UUID: Double]
    var allocations: [String: [UUID: Double]] = [:]
    var deficits: [String: Double] = [:]
    var incompatible: Set<String> = []
}
