import Foundation

nonisolated struct StashRefreshInput: Equatable, Sendable {
    var prediction: LevelsPredictionInput
    var cloudRevision: Int
    var importRevision: Int
}
