import Foundation

/// A recorded bookkeeping choice, independent of dose scheduling and prediction.
nonisolated enum InjectionSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case left
    case right

    var id: Self { self }
    var label: String { self == .left ? "Left" : "Right" }
    var abbreviation: String { self == .left ? "L" : "R" }
    var opposite: Self { self == .left ? .right : .left }
}
