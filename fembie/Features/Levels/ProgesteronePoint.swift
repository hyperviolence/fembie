import Foundation

/// Progesterone concentration is deliberately separate from E2's pg/mL type.
nonisolated struct ProgesteronePoint: Equatable, Sendable {
    let timestamp: Date
    let nanogramsPerMilliliter: Double
    var isDoseLandmark = false
}
