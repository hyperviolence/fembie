import Foundation

nonisolated enum StashCoverage: Equatable, Sendable {
    case depleted(firstUncovered: Date)
    case courseComplete
    case atLeastThrough(Date)
    case unavailable

    func description(now: Date) -> String {
        switch self {
        case .depleted(let date):
            let days = max(0, Int(date.timeIntervalSince(now) / 86_400))
            return
                "Estimated \(days.formatted(.number)) days remaining; first uncovered intake " +
                    "\(date.formatted(date: .abbreviated, time: .shortened))."
        case .courseComplete: return "Estimated stock covers the remaining scheduled course."
        case .atLeastThrough(let date):
            return
                "Estimated stock covers scheduled intakes through " +
                    "\(date.formatted(date: .abbreviated, time: .omitted))."
        case .unavailable:
            return
                "Coverage unavailable. Check matching medication, concentration, units, " +
                    "and whole-unit strength."
        }
    }
}
