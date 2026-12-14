import Foundation

/// Both failures are retained and original files remain available at the recovery directory.
nonisolated struct TrackingDataReplacementError: Error {
    let original: any Error
    let rollbackErrors: [any Error]
    let recoveryURL: URL
}
