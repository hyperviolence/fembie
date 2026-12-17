import Foundation

extension SyncSnapshot {
    nonisolated mutating func insertStash(_ state: StashState) throws {
        try state.validate()
        for lot in state.lots { try insert(lot, key: "stashLot/\(lot.id)") }
        for intake in state.intakes { try insert(intake, key: "stashIntake/\(intake.id)") }
        for binding in state.bindings { try insert(binding, key: "stashBinding/\(binding.id)") }
        try insert(
            StashSyncMetadata(
                reconciliationFloor: state.reconciliationFloor,
                resetAt: state.resetAt, preferences: state.preferences), key: "stashMetadata/settings")
    }

    nonisolated func validateStashRecord(key: String, data: Data) throws {
        let decoder = JSONDecoder()
        if key.hasPrefix("stashLot/") {
            let value = try decoder.decode(StashLot.self, from: data)
            guard key == "stashLot/\(value.id)" else { throw SyncError.invalidData }
            try value.validate()
        } else if key.hasPrefix("stashIntake/") {
            let value = try decoder.decode(StashIntake.self, from: data)
            guard key == "stashIntake/\(value.id)" else { throw SyncError.invalidData }
            try value.validate()
        } else if key.hasPrefix("stashBinding/") {
            let value = try decoder.decode(StashScheduleBinding.self, from: data)
            guard key == "stashBinding/\(value.id)" else { throw SyncError.invalidData }
        } else {
            guard key == "stashMetadata/settings" else { throw SyncError.invalidData }
            _ = try decoder.decode(StashSyncMetadata.self, from: data)
        }
    }

    nonisolated func stashState() throws -> StashState? {
        let hasRecords = records.keys.contains { $0.hasPrefix("stash") }
        guard hasRecords else { return nil }
        guard version >= 4, let data = records["stashMetadata/settings"] else { throw SyncError.invalidData }
        let metadata = try JSONDecoder().decode(StashSyncMetadata.self, from: data)
        let state = try StashState(
            lots: values(StashLot.self, prefix: "stashLot/"),
            bindings: values(StashScheduleBinding.self, prefix: "stashBinding/"),
            intakes: values(StashIntake.self, prefix: "stashIntake/"),
            reconciliationFloor: metadata.reconciliationFloor,
            resetAt: metadata.resetAt, preferences: metadata.preferences)
        try state.validate()
        return state
    }

    /// Reset and restore boundaries are monotonic, including when preferences conflict offline.
    nonisolated mutating func mergeStashFrontiers(local: Self, remote: Self, baseline: Self) throws {
        guard let data = records["stashMetadata/settings"] else { return }
        var metadata = try JSONDecoder().decode(StashSyncMetadata.self, from: data)
        let epochs = try [local, remote].compactMap { snapshot in
            try snapshot.records["stashMetadata/settings"].map {
                try JSONDecoder().decode(StashSyncMetadata.self, from: $0)
            }
        }
        metadata.resetAt = epochs.compactMap(\.resetAt).max()
        // A pre-reset restore frontier cannot fence off consumption of newly opened stock.
        metadata.reconciliationFloor = epochs.filter { $0.resetAt == metadata.resetAt }
            .compactMap(\.reconciliationFloor).max()
        try insert(metadata, key: "stashMetadata/settings")
        try suppressPreResetRecords(metadata: metadata, baseline: baseline)
        try mergeStashAliases(local: local, remote: remote, baseline: baseline)
        try mergeStashBindings(local: local, remote: remote)
        try closeSupersededStashBindings()
    }

    private nonisolated mutating func suppressPreResetRecords(
        metadata: StashSyncMetadata, baseline: Self
    ) throws {
        guard let reset = metadata.resetAt else { return }
        let sameEpoch = try baseline.records["stashMetadata/settings"].map {
            try JSONDecoder().decode(StashSyncMetadata.self, from: $0).resetAt == reset
        } ?? false
        for lot in try values(StashLot.self, prefix: "stashLot/") where lot.resetBoundary != reset {
            let key = "stashLot/\(lot.id)"
            if !sameEpoch || baseline.records[key] != records[key] { records[key] = nil }
        }
        for intake in try values(StashIntake.self, prefix: "stashIntake/") where intake.resetBoundary != reset {
            let key = "stashIntake/\(intake.id)"
            // A quiescent accepted snapshot is never rewritten merely by decoding or merging itself.
            if !sameEpoch || baseline.records[key] != records[key] { records[key] = nil }
        }
    }

    private nonisolated mutating func mergeStashAliases(local: Self, remote: Self, baseline: Self) throws {
        for var intake in try values(StashIntake.self, prefix: "stashIntake/") {
            for snapshot in [local, remote] {
                guard let data = snapshot.records["stashIntake/\(intake.id)"] else { continue }
                let other = try JSONDecoder().decode(StashIntake.self, from: data)
                guard other.regimenID == intake.regimenID, other.product == intake.product,
                    other.milligrams == intake.milligrams, other.scheduledAt == intake.scheduledAt
                else {
                    throw SyncError.invalidData
                }
                intake.eventAliases.formUnion(other.eventAliases)
            }
            try preserveIndependentStatus(intake: &intake, local: local, remote: remote, baseline: baseline)
            try insert(intake, key: "stashIntake/\(intake.id)")
        }
    }

    private nonisolated func preserveIndependentStatus(
        intake: inout StashIntake, local: Self,
        remote: Self, baseline: Self
    ) throws {
        let key = "stashIntake/\(intake.id)"
        guard let localData = local.records[key], let remoteData = remote.records[key]
        else { return }
        let decoder = JSONDecoder()
        let base = try baseline.records[key].map { try decoder.decode(StashIntake.self, from: $0) }
        let first = try decoder.decode(StashIntake.self, from: localData)
        let second = try decoder.decode(StashIntake.self, from: remoteData)
        let preserveFirst = base.map {
            (!first.hasSameStatus(as: $0) && second.hasSameStatus(as: $0))
                || ($0.hasSettledQuantity && first.settledQuantity == false
                    && second.lastAdjustment == .none)
        } ?? (second.lastAdjustment == .none
            && (first.lastAdjustment != .none || first.supersededByGenerationID != nil))
        if preserveFirst {
            intake.isActive = first.isActive
            intake.administeredAt = first.administeredAt
            intake.lastAdjustment = first.lastAdjustment
            intake.supersededByGenerationID = first.supersededByGenerationID
            intake.settledQuantity = first.settledQuantity
        }
    }

    private nonisolated mutating func mergeStashBindings(local: Self, remote: Self) throws {
        for var binding in try values(StashScheduleBinding.self, prefix: "stashBinding/") {
            for snapshot in [local, remote] {
                guard let data = snapshot.records["stashBinding/\(binding.id)"] else { continue }
                let other = try JSONDecoder().decode(StashScheduleBinding.self, from: data)
                guard other.configuration == binding.configuration,
                    other.predecessorID == binding.predecessorID,
                    other.regimenID == binding.regimenID
                else { throw SyncError.invalidData }
                binding.activatedAt = min(binding.activatedAt, other.activatedAt)
                binding.closedAt = [binding.closedAt, other.closedAt].compactMap { $0 }.max()
                binding.reconciledThrough = [binding.reconciledThrough, other.reconciledThrough].compactMap {
                    $0
                }.max()
            }
            try insert(binding, key: "stashBinding/\(binding.id)")
        }
    }

    private nonisolated mutating func closeSupersededStashBindings() throws {
        let bindings = try values(StashScheduleBinding.self, prefix: "stashBinding/")
        for regimen in try values(Regimen.self, prefix: "regimen/") {
            let open = bindings.filter { $0.regimenID == regimen.id && $0.closedAt == nil }
            let configuration = StashScheduleBinding.revision(of: regimen)
            let winner = open.filter { $0.configuration == configuration }.max {
                if $0.activatedAt != $1.activatedAt { return $0.activatedAt < $1.activatedAt }
                return $0.id < $1.id
            }
            let boundary = open.map { $0.reconciledThrough ?? $0.activatedAt }.max() ?? regimen.effectiveFrom
            for var binding in open where binding.id != winner?.id {
                binding.closedAt = max(boundary, binding.activatedAt)
                try insert(binding, key: "stashBinding/\(binding.id)")
            }
        }
    }

}
