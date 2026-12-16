import Foundation

extension SyncSnapshot {
    /// Offline schedule generations can describe one recurring occurrence with different IDs.
    /// Keep settled baseline quantities, preserve explicit intent, and union all event aliases.
    nonisolated mutating func mergeStashOccurrences(remote: Self, baseline: Self) throws {
        let settledBaselineIDs = Set(try baseline.values(StashIntake.self, prefix: "stashIntake/")
            .filter(\.hasSettledQuantity).map(\.id))
        try alignNewAssumptionsWithOwner(settledBaselineIDs: settledBaselineIDs)
        let intakes = try values(StashIntake.self, prefix: "stashIntake/")
            .filter { !$0.id.hasPrefix("individual/") }
        let groups = Dictionary(grouping: intakes) {
            "\($0.regimenID)|\($0.scheduledAt.timeIntervalSinceReferenceDate)"
        }
        let configurations = Dictionary(uniqueKeysWithValues:
            try values(StashScheduleBinding.self, prefix: "stashBinding/").map { ($0.id, $0.configuration) })
        let owners = Dictionary(uniqueKeysWithValues:
            try values(Regimen.self, prefix: "regimen/").map { ($0.id, StashScheduleBinding.revision(of: $0)) })
        for group in groups.values where group.count > 1 {
            let ordered = group.sorted { first, second in
                let firstBaseline = settledBaselineIDs.contains(first.id)
                let secondBaseline = settledBaselineIDs.contains(second.id)
                if firstBaseline != secondBaseline { return firstBaseline }
                let firstExplicit = first.lastAdjustment != .none
                let secondExplicit = second.lastAdjustment != .none
                if firstExplicit != secondExplicit { return firstExplicit }
                let firstOwner = configurations[String(first.id.split(separator: "/")[0])] == owners[first.regimenID]
                let secondOwner = configurations[String(second.id.split(separator: "/")[0])] == owners[second.regimenID]
                if firstOwner != secondOwner { return firstOwner }
                let firstRemote = remote.records["stashIntake/\(first.id)"] != nil
                let secondRemote = remote.records["stashIntake/\(second.id)"] != nil
                if firstRemote != secondRemote { return firstRemote }
                return first.id < second.id
            }
            guard var winner = ordered.first else { continue }
            if winner.lastAdjustment == .none, let explicit = ordered.first(where: { $0.lastAdjustment != .none }) {
                winner.isActive = explicit.isActive
                winner.administeredAt = explicit.administeredAt
                winner.lastAdjustment = explicit.lastAdjustment
                winner.supersededByGenerationID = nil
            }
            for other in group {
                winner.eventAliases.formUnion(other.eventAliases)
                if other.id != winner.id { records["stashIntake/\(other.id)"] = nil }
            }
            try insert(winner, key: "stashIntake/\(winner.id)")
        }
    }
    private nonisolated mutating func alignNewAssumptionsWithOwner(settledBaselineIDs: Set<String>) throws {
        let owners = try values(Regimen.self, prefix: "regimen/")
        let bindings = try values(StashScheduleBinding.self, prefix: "stashBinding/")
        for var intake in try values(StashIntake.self, prefix: "stashIntake/") {
            let key = "stashIntake/\(intake.id)"
            guard !intake.id.hasPrefix("individual/"), !settledBaselineIDs.contains(intake.id),
                intake.lastAdjustment == .none, intake.supersededByGenerationID == nil,
                let regimen = owners.first(where: { $0.id == intake.regimenID }),
                let binding = bindings.first(where: {
                    $0.regimenID == regimen.id && $0.closedAt == nil
                        && $0.configuration == StashScheduleBinding.revision(of: regimen)
                }), intake.scheduledAt > binding.activatedAt,
                let product = StashProduct.matching(regimen),
                let alias = intake.eventAliases.sorted(by: { $0.uuidString < $1.uuidString }).first
            else { continue }
            let event = InjectionEvent(
                id: alias, regimenID: regimen.id, scheduledAt: intake.scheduledAt,
                doseMilligramsOfEster: regimen.doseMilligramsOfEster)
            let identity = StashScheduleBinding.intakeID(event, regimen: regimen, generation: binding.id)
            if identity.hasPrefix("individual/") || !regimen.isRecurring
                || !(regimen.effectiveUntil.map { intake.scheduledAt < $0 } ?? true) {
                intake.isActive = false
                intake.supersededByGenerationID = binding.id
                intake.settledQuantity = false
                try insert(intake, key: key)
                continue
            }
            guard identity != intake.id else { continue }
            records[key] = nil
            intake.id = identity
            intake.product = product
            intake.milligrams = regimen.doseMilligramsOfEster
            if let existingData = records["stashIntake/\(identity)"] {
                var existing = try JSONDecoder().decode(StashIntake.self, from: existingData)
                existing.eventAliases.formUnion(intake.eventAliases)
                try insert(existing, key: "stashIntake/\(identity)")
            } else {
                try insert(intake, key: "stashIntake/\(identity)")
            }
        }
    }

}
