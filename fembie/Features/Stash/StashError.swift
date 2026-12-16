import Foundation

nonisolated enum StashError: LocalizedError { case invalidData
    case scheduleLimit

    var errorDescription: String? {
        switch self {
        case .invalidData: "The Stash data contains an invalid quantity, identity, or medication."
        case .scheduleLimit: "This schedule is too large to estimate safely."
        }
    }
}
