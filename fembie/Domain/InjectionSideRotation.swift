import Foundation

/// Only explicitly recorded administrations at or before `now` anchor rotation.
nonisolated enum InjectionSideRotation {
    static func actualDate(of event: InjectionEvent, now: Date) -> Date? {
        let date: Date
        switch event.adjustment {
        case .confirmed: date = event.scheduledAt
        case .moved(let actualAt): date = actualAt
        case .none, .skipped: return nil
        }
        return date <= now ? date : nil
    }

    static func nextSide(in regimen: Regimen, now: Date, through date: Date? = nil,
                         excluding eventID: UUID? = nil) -> InjectionSide? {
        guard regimen.supportsInjectionSides, let first = regimen.firstInjectionSide else { return nil }
        let cutoff = min(date ?? now, now)
        let latest = regimen.injectionEvents.filter {
            $0.id != eventID && $0.injectionSide != nil && actualDate(of: $0, now: cutoff) != nil
        }.max { lhs, rhs in
            let left = actualDate(of: lhs, now: now) ?? .distantPast
            let right = actualDate(of: rhs, now: now) ?? .distantPast
            return left == right ? lhs.id.uuidString < rhs.id.uuidString : left < right
        }
        return latest?.injectionSide?.opposite ?? first
    }
}
