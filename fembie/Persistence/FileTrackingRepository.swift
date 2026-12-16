import Foundation

/// One app-owned actor serializes reads and atomic writes to local JSON stores.
actor FileTrackingRepository: TrackingRepository {
    var regimensCache: [Regimen]?
    var injectionEventsCache: [InjectionEvent]?
    var checkInsCache: [CheckIn]?
    var labResultsCache: [LabResult]?
    var stashCache: StashState?
    let clock: @Sendable () -> Date
    let baseURL: URL
    let encoder: JSONEncoder
    let decoder: JSONDecoder
    let replacementWriter: @Sendable (Data, URL) throws -> Void

    enum Store: String, CaseIterable {
        case stash = "stash.json"
        case syncVersion = "syncVersion.json"
        case regimens = "regimens.json"
        case injectionEvents = "injectionEvents.json"
        case checkIns = "checkIns.json"
        case labResults = "labResults.json"
    }

    // Loading happens on the actor, rather than escaping self during initialization.
    init(baseURL: URL = URL.applicationSupportDirectory.appending(path: "Tracking", directoryHint: .isDirectory),
         clock: @escaping @Sendable () -> Date = { Date() },
         replacementWriter: @escaping @Sendable (Data, URL) throws -> Void = { data, url in
             try data.write(to: url, options: .atomic)
         }) {
        self.baseURL = baseURL
        self.clock = clock
        self.replacementWriter = replacementWriter
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        self.decoder = decoder
    }

    func regimens() throws -> [Regimen] {
        if let regimensCache { return regimensCache }
        let values: [Regimen] = try load(from: .regimens)
        for value in values { try value.validate() }
        if let version = values.map(\.requiredSyncVersion).max(), version > 1 { try raiseSyncVersion(to: version) }
        regimensCache = values
        return values
    }

    func injectionEvents() throws -> [InjectionEvent] {
        if let injectionEventsCache { return injectionEventsCache }
        let values: [InjectionEvent] = try load(from: .injectionEvents)
        for event in values where event.injectionSide != nil {
            try event.validate()
            guard try regimens().first(where: { $0.id == event.regimenID })?.supportsInjectionSides == true else {
                throw RegimenValidationError.invalidSchedule
            }
        }
        if values.contains(where: { $0.injectionSide != nil }) { try raiseSyncVersion(to: 3) }
        injectionEventsCache = values
        return values
    }

    func checkIns() throws -> [CheckIn] {
        if let checkInsCache { return checkInsCache }
        let values: [CheckIn] = try load(from: .checkIns)
        checkInsCache = values
        return values
    }

    func labResults() throws -> [LabResult] {
        if let labResultsCache { return labResultsCache }
        let values: [LabResult] = try load(from: .labResults)
        labResultsCache = values
        return values
    }

    func resetRegimenDataWithoutStash() throws {
        // A reset must also recover stores whose JSON can no longer be decoded.
        let previousEvents = try? injectionEvents()
        let previousRegimens = try? regimens()
        do {
            try persist([InjectionEvent](), to: .injectionEvents)
            try persist([Regimen](), to: .regimens)
        } catch {
            // A reset spans two files. Restore either file that was already changed
            // so callers never observe an intentionally half-cleared repository.
            if let previousEvents { try? persist(previousEvents, to: .injectionEvents) }
            if let previousRegimens { try? persist(previousRegimens, to: .regimens) }
            throw error
        }
        injectionEventsCache = []
        regimensCache = []
    }

    func resetWellbeingData() throws {
        try persist([CheckIn](), to: .checkIns)
        checkInsCache = []
    }

    func save(_ result: LabResult) throws {
        try result.validate()
        var values = try labResults()
        upsert(&values, item: result)
        try persist(values, to: .labResults)
        labResultsCache = values
    }

    func deleteLabResult(id: UUID) throws {
        var values = try labResults()
        guard values.contains(where: { $0.id == id }) else { return }
        values.removeAll { $0.id == id }
        try persist(values, to: .labResults)
        labResultsCache = values
    }

    func saveWithoutStash(_ regimen: Regimen) throws {
        try regimen.validate()
        if !regimen.supportsInjectionSides,
           try injectionEvents().contains(where: { $0.regimenID == regimen.id && $0.injectionSide != nil }) {
            throw RegimenValidationError.injectionHistoryConflict
        }
        try raiseSyncVersion(to: regimen.requiredSyncVersion)
        // A valid save can also recover a store whose previous JSON is corrupt.
        var values = (try? regimens()) ?? []
        upsert(&values, item: regimen)
        values.sort { $0.effectiveFrom < $1.effectiveFrom }
        if regimen.injectionEvents.contains(where: { $0.injectionSide != nil }) {
            let events = try injectionEvents()
            let nested = Dictionary(uniqueKeysWithValues: regimen.injectionEvents.map { ($0.id, $0) })
            let normalized = events.map { event in
                guard event.regimenID == regimen.id, let replacement = nested[event.id],
                      replacement.injectionSide != nil else { return event }
                return replacement
            }
            try persistSideLinkedData(regimens: values, events: normalized)
            injectionEventsCache = normalized
        } else {
            try persist(values, to: .regimens)
        }
        regimensCache = values
    }

    func deleteRegimenWithoutStash(id: UUID) throws {
        var savedRegimens = try regimens()
        guard savedRegimens.contains(where: { $0.id == id }) else { return }
        let previousRegimens = savedRegimens
        let previousEvents = try injectionEvents()
        savedRegimens.removeAll { $0.id == id }
        let remainingEvents = previousEvents.filter { $0.regimenID != id }
        do {
            try persist(savedRegimens, to: .regimens)
            try persist(remainingEvents, to: .injectionEvents)
        } catch {
            try? persist(previousRegimens, to: .regimens)
            try? persist(previousEvents, to: .injectionEvents)
            throw error
        }
        regimensCache = savedRegimens
        injectionEventsCache = remainingEvents
    }

}

extension FileTrackingRepository {
    func saveWithoutStash(_ event: InjectionEvent) throws {
        try event.validate()
        if event.injectionSide != nil {
            guard try regimens().first(where: { $0.id == event.regimenID })?.supportsInjectionSides == true else {
                throw RegimenValidationError.invalidSchedule
            }
            try raiseSyncVersion(to: 3)
        }
        var values = try injectionEvents()
        upsert(&values, item: event)
        if event.injectionSide != nil {
            var owners = try regimens()
            if let owner = owners.firstIndex(where: { $0.id == event.regimenID }),
               let nested = owners[owner].injectionEvents.firstIndex(where: { $0.id == event.id }) {
                owners[owner].injectionEvents[nested] = event
                try owners[owner].validate()
                try persistSideLinkedData(regimens: owners, events: values)
                regimensCache = owners
            } else {
                try persist(values, to: .injectionEvents)
            }
        } else {
            try persist(values, to: .injectionEvents)
        }
        injectionEventsCache = values
    }

    func deleteCustomMetric(id: UUID) throws {
        var values = try checkIns()
        for index in values.indices {
            values[index].customRatings.removeAll { $0.id == id }
        }
        // Commit the entire change atomically before updating the in-memory cache.
        try persist(values, to: .checkIns)
        checkInsCache = values
    }

    func save(_ checkIn: CheckIn) throws {
        try checkIn.validate()
        var values = try checkIns()
        upsert(&values, item: checkIn)
        try persist(values, to: .checkIns)
        checkInsCache = values
    }

    func replaceTrackingDataWithoutStash(regimens: [Regimen], injectionEvents: [InjectionEvent],
                                         checkIns: [CheckIn]) throws {
        for regimen in regimens { try regimen.validate() }
        for event in injectionEvents where event.injectionSide != nil {
            guard regimens.first(where: { $0.id == event.regimenID })?.supportsInjectionSides == true else {
                throw RegimenValidationError.invalidSchedule
            }
            try event.validate()
        }
        try validateSideReplacement(regimens: regimens, events: injectionEvents)
        let replacements = try [
            (baseURL.appending(path: Store.regimens.rawValue), encoder.encode(regimens)),
            (baseURL.appending(path: Store.injectionEvents.rawValue), encoder.encode(injectionEvents)),
            (baseURL.appending(path: Store.checkIns.rawValue), encoder.encode(checkIns))
        ]
        // Snapshot bytes, not decoded values: a backup must also recover corrupt JSON.
        let replacement = try TrackingDataReplacement(files: replacements, baseURL: baseURL)
        let version = max(regimens.map(\.requiredSyncVersion).max() ?? 1,
                          injectionEvents.contains { $0.injectionSide != nil } ? 3 : 1)
        try raiseSyncVersion(to: version)
        try replacement.commit(using: replacementWriter)
        regimensCache = regimens
        injectionEventsCache = injectionEvents
        checkInsCache = checkIns
    }

    func syncSnapshot() throws -> SyncSnapshot {
        var snapshot = SyncSnapshot(version: try syncVersion())
        for value in try regimens() { try snapshot.insert(value, key: "regimen/\(value.id)") }
        for value in try injectionEvents() { try snapshot.insert(value, key: "event/\(value.id)") }
        for value in try checkIns() { try snapshot.insert(value, key: "checkIn/\(value.id)") }
        for value in try labResults() { try snapshot.insert(value, key: "lab/\(value.id)") }
        if hasStash { try snapshot.insertStash(stashState()) }
        return snapshot
    }

    /// Rebase edits made during network requests before replacing local data.
    func applySyncSnapshot(_ remote: SyncSnapshot, captured: SyncSnapshot) throws -> Bool {
        try remote.validate()
        try raiseSyncVersion(to: remote.version)
        let current = try syncSnapshot()
        let merged = try SyncSnapshot.merge(local: remote, remote: current, baseline: captured)
        let regimens = try merged.values(Regimen.self, prefix: "regimen/")
        let events = try merged.values(InjectionEvent.self, prefix: "event/")
        let checkIns = try merged.values(CheckIn.self, prefix: "checkIn/")
        let labs = try merged.values(LabResult.self, prefix: "lab/")
        for value in regimens { try value.validate() }
        for value in events { try value.validate() }
        for value in checkIns { try value.validate() }
        for value in labs { try value.validate() }
        let stash = try merged.stashState()
        let oldLabs = try labResults()
        do {
            try persist(labs, to: .labResults)
            try replaceTrackingData(regimens: regimens, injectionEvents: events, checkIns: checkIns,
                                    stash: stash, at: clock())
        } catch {
            try? persist(oldLabs, to: .labResults)
            throw error
        }
        labResultsCache = labs
        return current.records != merged.records.filter { !$0.key.hasPrefix("preference/") }
    }

    func syncVersion() throws -> Int {
        do {
            let data = try Data(contentsOf: baseURL.appending(path: Store.syncVersion.rawValue))
            let version = try decoder.decode(Int.self, from: data)
            guard (1...4).contains(version) else { throw SyncError.unsupportedVersion }
            return version
        } catch CocoaError.fileReadNoSuchFile {
            return 1
        }
    }

    func raiseSyncVersion(to version: Int) throws {
        let current = try syncVersion()
        if version > current { try persist(version, to: .syncVersion) }
    }

    func load<Element: Decodable>(from store: Store) throws -> [Element] {
        let data: Data
        do {
            data = try Data(contentsOf: baseURL.appending(path: store.rawValue))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try decoder.decode([Element].self, from: data)
    }

    func validateSideReplacement(regimens: [Regimen], events: [InjectionEvent]) throws {
        guard regimens.contains(where: \.hasInjectionSideMetadata)
            || events.contains(where: { $0.injectionSide != nil }) else { return }
        var snapshot = SyncSnapshot()
        for regimen in regimens { try snapshot.insert(regimen, key: "regimen/\(regimen.id)") }
        for event in events { try snapshot.insert(event, key: "event/\(event.id)") }
        try snapshot.validate()
    }

    /// Side-bearing duplicate IDs represent one event, committed together in both legacy stores.
    func persistSideLinkedData(regimens: [Regimen], events: [InjectionEvent]) throws {
        let files = try [
            (baseURL.appending(path: Store.regimens.rawValue), encoder.encode(regimens)),
            (baseURL.appending(path: Store.injectionEvents.rawValue), encoder.encode(events))
        ]
        let replacement = try TrackingDataReplacement(files: files, baseURL: baseURL)
        try replacement.commit(using: replacementWriter)
    }

    func persist<T: Encodable>(_ value: T, to store: Store) throws {
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try data.write(to: baseURL.appending(path: store.rawValue), options: .atomic)
    }

    func upsert<T: Identifiable>(_ array: inout [T], item: T) {
        if let index = array.firstIndex(where: { $0.id == item.id }) {
            array[index] = item
        } else {
            array.append(item)
        }
    }
}
