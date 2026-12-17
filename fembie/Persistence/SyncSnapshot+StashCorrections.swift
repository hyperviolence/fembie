import Foundation

extension SyncSnapshot {
    /// A ledger correction wins over an incidental stale event copy from a regimen edit.
    nonisolated mutating func reconcileStashEventCopies() throws {
        guard let state = try stashState() else { return }
        var corrections: [UUID: InjectionAdjustment] = [:]
        for intake in state.intakes {
            for alias in intake.eventAliases { corrections[alias] = intake.lastAdjustment }
        }
        for var regimen in try values(Regimen.self, prefix: "regimen/") { for index in regimen.injectionEvents.indices {
                if let adjustment = corrections[regimen.injectionEvents[index].id] {
                    regimen.injectionEvents[index].adjustment = adjustment
                }
            }
            try insert(regimen, key: "regimen/\(regimen.id)")
        }
        for var event in try values(InjectionEvent.self, prefix: "event/") {
            if let adjustment = corrections[event.id] { event.adjustment = adjustment }
            try insert(event, key: "event/\(event.id)")
        }
    }
}
