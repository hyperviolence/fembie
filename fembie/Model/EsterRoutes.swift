import Foundation

struct EsterRoutes {
    static func getRoutes(ester: EstradiolType) -> [EstradiolRoute] {
        switch ester {
        case .estradiolEnanthate:
            return [.subcutaneous, .intramuscular]
        case .estradiolValerate, .estradiolUndecyclate:
            return [.intramuscular]
        case .estradiolOral:
            return [.oral, .sublingual]
        case .estradiolGel:
            return [.transdermal]
        case .estradiolPatch:
            return [.patch]
        }
    }
}

