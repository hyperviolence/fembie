import Foundation

/// A versioned, record-level snapshot. Missing keys represent deletions relative to a baseline.
nonisolated struct SyncSnapshot: Codable, Equatable, Sendable {
    var version = 1
    var records: [String: Data] = [:]

    mutating func insert<T: Encodable>(_ value: T, key: String) throws {
        if value is StashLot || value is StashIntake || value is StashScheduleBinding || value is StashSyncMetadata {
            version = max(version, 4)
        }
        if let regimen = value as? Regimen { version = max(version, regimen.requiredSyncVersion) }
        if let event = value as? InjectionEvent, event.injectionSide != nil { version = max(version, 3) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        records[key] = try encoder.encode(value)
    }

    func values<T: Decodable>(_ type: T.Type, prefix: String) throws -> [T] {
        try records.keys.sorted().filter { $0.hasPrefix(prefix) }.map {
            try JSONDecoder().decode(type, from: records[$0] ?? Data())
        }
    }

    func validate() throws {
        guard (1...4).contains(version) else { throw SyncError.unsupportedVersion }
        for (key, data) in records { try validateRecord(key: key, data: data) }
        _ = try stashState()
        try validateSideOwners()
        try validateSideEventCopies()
    }

    private func validateRecord(key: String, data: Data) throws {
        if key.hasPrefix("stash") {
            guard version >= 4 else { throw SyncError.unsupportedVersion }
            try validateStashRecord(key: key, data: data)
            return
        }
        let decoder = JSONDecoder()
        switch key.split(separator: "/").first {
        case "regimen":
            let value = try decoder.decode(Regimen.self, from: data)
            try validateIdentity(value.id, key: key, prefix: "regimen/")
            try value.validate()
            try validateSubstanceVersion(value)
        case "event":
            let value = try decoder.decode(InjectionEvent.self, from: data)
            try validateIdentity(value.id, key: key, prefix: "event/")
            try value.validate()
            try validateEventVersion(value)
        case "checkIn":
            let value = try decoder.decode(CheckIn.self, from: data)
            try validateIdentity(value.id, key: key, prefix: "checkIn/")
            try value.validate()
        case "lab":
            let value = try decoder.decode(LabResult.self, from: data)
            try validateIdentity(value.id, key: key, prefix: "lab/")
            try value.validate()
        case "preference": try validatePreference(key: key, data: data)
        default: throw SyncError.invalidData
        }
    }

    private func validateIdentity(_ id: UUID, key: String, prefix: String) throws {
        guard key == prefix + id.uuidString else { throw SyncError.invalidData }
    }

    private func validatePreference(key: String, data: Data) throws {
        let decoder = JSONDecoder()
        switch key {
        case "preference/levelsNotificationPreferences":
            _ = try decoder.decode(LevelsNotificationPreferences.self, from: data)
        case "preference/regimenNotificationPreferences":
            _ = try decoder.decode(RegimenNotificationPreferences.self, from: data)
        case "preference/checkInReminderPreferences":
            let value = try decoder.decode(CheckInReminderPreferences.self, from: data)
            guard (0...23).contains(value.hour), (0...59).contains(value.minute) else { throw SyncError.invalidData }
        case "preference/useLatestE2ResultForLevelsCalibration":
            _ = try decoder.decode(Bool.self, from: data)
        default: throw SyncError.invalidData
        }
    }

    private func validateEventVersion(_ event: InjectionEvent) throws {
        guard event.injectionSide == nil || version >= 3 else { throw SyncError.unsupportedVersion }
    }

    private func validateSideOwners() throws {
        let regimens = try values(Regimen.self, prefix: "regimen/")
        let owners = Dictionary(uniqueKeysWithValues: regimens.map { ($0.id, $0) })
        for event in try values(InjectionEvent.self, prefix: "event/") where event.injectionSide != nil {
            guard owners[event.regimenID]?.supportsInjectionSides == true else { throw SyncError.invalidData }
        }
    }

    private func validateSideEventCopies() throws {
        guard version >= 3 else { return }
        let decoder = JSONDecoder()
        for regimen in try values(Regimen.self, prefix: "regimen/") {
            for nested in regimen.injectionEvents {
                guard let data = records["event/\(nested.id)"] else { continue }
                let separate = try decoder.decode(InjectionEvent.self, from: data)
                guard nested == separate else { throw SyncError.invalidData }
            }
        }
    }

    /// In v3, the independently merged event record owns an existing duplicate ID.
    private mutating func reconcileSideEventCopies() throws {
        guard version >= 3 else { return }
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for var regimen in try values(Regimen.self, prefix: "regimen/") {
            for index in regimen.injectionEvents.indices {
                let key = "event/\(regimen.injectionEvents[index].id)"
                guard let data = records[key] else { continue }
                regimen.injectionEvents[index] = try decoder.decode(InjectionEvent.self, from: data)
            }
            try regimen.validate()
            records["regimen/\(regimen.id)"] = try encoder.encode(regimen)
        }
    }

    private func validateSubstanceVersion(_ regimen: Regimen) throws {
        guard version >= regimen.requiredSyncVersion else { throw SyncError.unsupportedVersion }
    }

    private func validateSideMetadataVersion() throws {
        let decoder = JSONDecoder()
        for (key, data) in records {
            if key.hasPrefix("regimen/") {
                let regimen = try decoder.decode(Regimen.self, from: data)
                guard version >= regimen.requiredSyncVersion else { throw SyncError.unsupportedVersion }
            } else if key.hasPrefix("event/") {
                let event = try decoder.decode(InjectionEvent.self, from: data)
                guard event.injectionSide == nil || version >= 3 else { throw SyncError.unsupportedVersion }
            }
        }
    }

    /// Independent edits are combined. If both devices changed the same record,
    /// the already-uploaded version wins, including deletions.
    static func merge(local: Self, remote: Self, baseline: Self) throws -> Self {
        guard [local.version, remote.version, baseline.version].allSatisfy({ (1...4).contains($0) }) else {
            throw SyncError.unsupportedVersion
        }
        try local.validateSideMetadataVersion()
        try remote.validateSideMetadataVersion()
        try baseline.validateSideMetadataVersion()
        try local.validateSideEventCopies()
        try remote.validateSideEventCopies()
        try baseline.validateSideEventCopies()
        var result = remote
        // Sticky compatibility fence: old clients must not silently erase treatment or side metadata.
        result.version = max(local.version, remote.version, baseline.version)
        for key in Set(local.records.keys).union(baseline.records.keys) {
            if local.records[key] != baseline.records[key],
               remote.records[key] == baseline.records[key] {
                result.records[key] = local.records[key]
            }
        }
        try result.mergeStashFrontiers(local: local, remote: remote, baseline: baseline)
        try result.mergeStashOccurrences(remote: remote, baseline: baseline)
        try result.reconcileSideEventCopies()
        try result.reconcileStashEventCopies()
        try result.validateSideMetadataVersion()
        _ = try result.stashState()
        return result
    }
}
