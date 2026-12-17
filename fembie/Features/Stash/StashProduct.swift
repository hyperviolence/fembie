import Foundation

/// Exact medication identity. Different estradiol esters never share inventory.
nonisolated struct StashProduct: Codable, Hashable, Sendable {
    enum Form: String, Codable, CaseIterable, Sendable { case injection, gel, oralProgesterone
    }

    var form: Form
    var formulation: String

    func validate() throws {
        switch form {
        case .injection:
            guard
                [EstradiolType.estradiolEnanthate, .estradiolValerate, .estradiolUndecyclate]
                    .map(\.displayName).contains(formulation)
            else { throw StashError.invalidData }
        case .gel:
            guard formulation == EstradiolType.estradiolGel.displayName else { throw StashError.invalidData }
        case .oralProgesterone:
            guard formulation == RegimenSubstance.progesteroneFormulation else {
                throw StashError.invalidData
            }
        }
    }

    static func matching(_ regimen: Regimen) -> Self? {
        let candidate: Self
        if regimen.treatment == .progesterone, regimen.route == .oral {
            candidate = Self(form: .oralProgesterone, formulation: regimen.ester)
        } else {
            guard regimen.treatment == .estradiol else { return nil }
            switch regimen.route {
            case .intramuscular, .subcutaneous: candidate = Self(form: .injection, formulation: regimen.ester)
            case .transdermal: candidate = Self(form: .gel, formulation: regimen.ester)
            default: return nil
            }
        }
        do {
            try candidate.validate()
            return candidate
        } catch { return nil }
    }
}
