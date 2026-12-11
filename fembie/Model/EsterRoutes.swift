import Foundation

struct EsterRoutes {
    static func getRoutes(ester: EstradiolType) -> [EstradiolRoute] {
        switch ester {
        case .estradiolEnanthate:
            return [.subcutaneous, .intramuscular]
        case .estradiolValerate:
            return [.intramuscular, .subcutaneous]
        case .estradiolUndecyclate:
            return [.intramuscular, .subcutaneous]
        case .estradiolOral:
            return [.oral, .sublingual]
        case .estradiolGel:
            return [.transdermal]
        case .estradiolPatch:
            return [.patch]
        }
    }
}

