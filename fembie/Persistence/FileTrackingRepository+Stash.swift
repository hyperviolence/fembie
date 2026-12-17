import Foundation

extension FileTrackingRepository {
    func exportTrackingData(appVersion: String?, now: Date) throws -> DataExport {
        let stash = try reconcileStash(now: now)
        return try DataExport(
            appVersion: appVersion, regimens: regimens(),
            injectionEvents: injectionEvents(), checkIns: checkIns(), stash: stash)
    }

    func stashState() throws -> StashState {
        if let stashCache { return stashCache }
        let data: Data
        do { data = try Data(contentsOf: baseURL.appending(path: Store.stash.rawValue)) } catch CocoaError
            .fileReadNoSuchFile { return StashState() }
        let state = try decoder.decode(StashState.self, from: data)
        try state.validate()
        try raiseSyncVersion(to: 4)
        stashCache = state
        return state
    }

    func reconcileStash(now: Date) throws -> StashState {
        let state = try stashState()
        guard hasStash else { return state }
        let reconciled = try StashLedger().reconciling(
            state, regimens: regimens(), events: injectionEvents(), now: now)
        if state != reconciled { try writeStash(reconciled) }
        return reconciled
    }

    func saveStashLot(_ lot: StashLot) throws {
        try lot.validate()
        try mutateWithStash(force: true) { state in
            var addition = lot
            addition.resetBoundary = state.resetAt
            if let existing = state.lots.first(where: { $0.id == lot.id }) {
                guard existing == addition else { throw StashError.invalidData }
            } else {
                state.lots.append(addition)
            }
        }
    }

    func removeStashLot(id: UUID, at date: Date) throws {
        try mutateWithStash { state in
            guard let index = state.lots.firstIndex(where: { $0.id == id }) else { return }
            if state.lots[index].removedAt == nil { state.lots[index].removedAt = date }
        }
    }

    func resetStash(at date: Date) throws {
        var state = try stashState()
        state.lots = []
        state.intakes = []
        state.resetAt = Date(
            timeIntervalSinceReferenceDate: max(
                date.timeIntervalSinceReferenceDate,
                state.resetAt?.timeIntervalSinceReferenceDate.nextUp ?? -.infinity))
        // An explicit stock reset starts a new epoch, including after a later legacy-import frontier.
        state.reconciliationFloor = date
        state.rebase(at: date)
        try mutateWithStash(force: true, settleBefore: false, reconcileAfter: false, initialState: state) { _ in
        }

    }

    func saveStashPreferences(_ preferences: StashPreferences) throws {
        try preferences.validate()
        try mutateWithStash(force: true) { state in state.preferences = preferences }
    }

    func save(_ regimen: Regimen) throws {
        try mutateWithStash { _ in try saveWithoutStash(regimen) }
    }

    func save(_ event: InjectionEvent) throws {
        try mutateWithStash { _ in try saveWithoutStash(event) }
    }

    func deleteRegimen(id: UUID) throws {
        try mutateWithStash { _ in try deleteRegimenWithoutStash(id: id) }
    }

    func resetRegimenData() throws {
        let original = try stashState()
        let settled =
            (try? StashLedger().reconciling(
                original, regimens: regimens(),
                events: injectionEvents(), now: clock())) ?? original
        try mutateWithStash(settleBefore: false, initialState: settled) { state in
            try resetRegimenDataWithoutStash()
            state.rebase(at: clock())
        }
    }

    func replaceTrackingData(regimens: [Regimen], injectionEvents: [InjectionEvent], checkIns: [CheckIn])
        throws {
        try replaceTrackingData(
            regimens: regimens, injectionEvents: injectionEvents,
            checkIns: checkIns, stash: nil, at: clock())
    }

    func replaceTrackingData(
        regimens: [Regimen], injectionEvents: [InjectionEvent], checkIns: [CheckIn],
        stash: StashState?, at date: Date
    ) throws {
        try stash?.validate()
        var initial = stash
        if stash == nil, hasStash {
            initial = try stashState()
            // Valid old tracking must settle; unreadable tracking is recoverable by a validated restore.
            if let oldRegimens = try? self.regimens(), let oldEvents = try? self.injectionEvents(),
                let preserved = initial {
                initial = try StashLedger().reconciling(
                    preserved, regimens: oldRegimens, events: oldEvents, now: date)
            }
        }
        try mutateWithStash(
            force: stash != nil, settleBefore: false, reconcileAfter: stash == nil,
            initialState: initial
        ) { state in
            try replaceTrackingDataWithoutStash(
                regimens: regimens, injectionEvents: injectionEvents, checkIns: checkIns)
            if let stash { state = stash } else { state.rebase(at: date) }
        }
    }

    var hasStash: Bool {
        stashCache != nil
            || FileManager.default.fileExists(atPath: baseURL.appending(path: Store.stash.rawValue).path)
    }

    func writeStash(_ state: StashState) throws {
        try state.validate()
        try raiseSyncVersion(to: 4)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try replacementWriter(encoder.encode(state), baseURL.appending(path: Store.stash.rawValue))
        stashCache = state
    }

    /// Settle the old schedule before any owner mutation, then publish the ledger with the new files.
    func mutateWithStash(
        force: Bool = false, settleBefore: Bool = true, reconcileAfter: Bool = true,
        initialState: StashState? = nil, _ mutation: (inout StashState) throws -> Void
    ) throws {
        guard force || hasStash else {
            var empty = StashState()
            try mutation(&empty)
            return
        }
        let previousCaches = (regimensCache, injectionEventsCache, checkInsCache, labResultsCache, stashCache)
        var state = try initialState ?? stashState()
        if settleBefore {
            state = try StashLedger().reconciling(
                state, regimens: regimens(), events: injectionEvents(), now: clock())
        }
        let transaction = try StashTrackingTransaction(
            urls: Store.allCases.map { baseURL.appending(path: $0.rawValue) }, baseURL: baseURL)
        do {
            try transaction.commit( {
                    try mutation(&state)
                    if reconcileAfter {
                        state = try StashLedger().reconciling(
                            state, regimens: regimens(), events: injectionEvents(), now: clock())
                    }
                    try writeStash(state)
                }, using: replacementWriter)
        } catch {
            regimensCache = previousCaches.0
            injectionEventsCache = previousCaches.1
            checkInsCache = previousCaches.2
            labResultsCache = previousCaches.3
            stashCache = previousCaches.4
            throw error
        }
    }
}
