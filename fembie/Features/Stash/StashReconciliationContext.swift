import Foundation

nonisolated struct StashReconciliationContext: Sendable {
    var regimen: Regimen
    var binding: StashScheduleBinding
    var product: StashProduct
    var now: Date
}
