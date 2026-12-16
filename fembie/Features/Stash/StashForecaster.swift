import Foundation

/// Every regimen draws from one chronological pool, including overlapping treatments.
nonisolated struct StashForecaster: Sendable {
    func forecast(
        state: StashState, regimens: [Regimen], events: [InjectionEvent], now: Date,
        calendar: Calendar = .current
    ) -> StashForecastResult {
        let current = StashAllocator().allocate(lots: state.lots, intakes: state.intakes)
        var result = StashForecastResult(current: current, evaluatedAt: now)
        guard let horizon = calendar.date(byAdding: .year, value: 5, to: now) else { return result }
        var future: [StashIntake] = []
        var bounded: Set<UUID> = []
        for regimen in regimens {
            guard let product = StashProduct.matching(regimen) else {
                result.coverage[regimen.id] = .unavailable
                continue
            }
            do {
                let demands = try demands(
                    regimen: regimen, state: state, events: events, now: now, horizon: horizon)
                future.append(
                    contentsOf: demands.map { key, event in
                        StashIntake(
                            id: "forecast/\(key)", regimenID: regimen.id, eventAliases: [event.id],
                            scheduledAt: event.scheduledAt, administeredAt: actualDate(event),
                            product: product,
                            milligrams: event.doseMilligramsOfEster, isActive: true)
                    })
                if regimen.isRecurring && (regimen.effectiveUntil.map { $0 > horizon } ?? true) {
                    bounded.insert(regimen.id)
                }
                result.coverage[regimen.id] =
                    bounded.contains(regimen.id) ? .atLeastThrough(horizon) : .courseComplete
            } catch { result.coverage[regimen.id] = .unavailable }
        }
        let allocation = StashAllocator().allocate(lots: state.lots, intakes: state.intakes + future)
        applyShortages(future: future, allocation: allocation, result: &result)
        return result
    }

    private func applyShortages(
        future: [StashIntake], allocation: StashAllocation,
        result: inout StashForecastResult
    ) { for intake in future.sorted(by: {
            if $0.administeredAt != $1.administeredAt { return $0.administeredAt < $1.administeredAt }
            return $0.id < $1.id
        }) {
            guard allocation.deficits[intake.id] != nil else { continue }
            if allocation.incompatible.contains(intake.id) {
                result.incompatibleProducts.insert(intake.product)
                result.coverage[intake.regimenID] = .unavailable
            } else if case .depleted = result.coverage[intake.regimenID] {
                continue
            } else if result.coverage[intake.regimenID] != .unavailable {
                result.coverage[intake.regimenID] = .depleted(firstUncovered: intake.administeredAt)
            }
            if result.firstUncoveredByProduct[intake.product] == nil {
                result.firstUncoveredByProduct[intake.product] = intake.administeredAt
            }
        }
    }

    private func demands(
        regimen: Regimen, state: StashState, events: [InjectionEvent],
        now: Date, horizon: Date
    ) throws -> [String: InjectionEvent] {
        try regimen.validate()
        let configuration = StashScheduleBinding.revision(of: regimen)
        let activeBinding = state.bindings.last {
                $0.regimenID == regimen.id && $0.configuration == configuration && $0.closedAt == nil
            }
        let generation = activeBinding?.id
            ?? StashScheduleBinding.generation(configuration: configuration, predecessor: nil)
        var candidates: [String: InjectionEvent] = [:]
        if regimen.isRecurring {
            let seconds = regimen.intervalHours * 3600
            let first = max(0, (now.timeIntervalSince(regimen.effectiveFrom) / seconds).rounded(.down))
            let upper = min(horizon, regimen.effectiveUntil ?? horizon)
            let last = (upper.timeIntervalSince(regimen.effectiveFrom) / seconds).rounded(.down)
            guard first.isFinite, last.isFinite, last < Double(Int.max), last - first <= 10_000 else {
                throw StashError.scheduleLimit
            }
            if last >= first { for index in Int(first)...Int(last) {
                    let date = regimen.effectiveFrom.addingTimeInterval(Double(index) * seconds)
                    guard date > now, regimen.effectiveUntil.map({ date < $0 }) ?? true else { continue }
                    let event = InjectionEvent(
                        id: UUID(), regimenID: regimen.id, scheduledAt: date,
                        doseMilligramsOfEster: regimen.doseMilligramsOfEster)
                    candidates[
                        StashScheduleBinding.intakeID(event, regimen: regimen, generation: generation)] =
                        event
                }
            }
        }
        for event in regimen.injectionEvents + events where event.regimenID == regimen.id {
            candidates[StashScheduleBinding.intakeID(event, regimen: regimen, generation: generation)] = event
        }
        candidates = applyingLedgerCorrections(
            candidates, state: state, regimen: regimen, generation: generation,
            activatedAt: activeBinding?.activatedAt ?? now)
        let settledAliases = Set(state.intakes.filter(\.isActive).flatMap(\.eventAliases))
        let settledIDs = Set(state.intakes.filter(\.isActive).map(\.id))
        return candidates.filter { key, event in
            event.adjustment != .skipped && actualDate(event) > now && actualDate(event) <= horizon
                && !settledAliases.contains(event.id) && !settledIDs.contains(key)
        }
    }

    private func applyingLedgerCorrections(
        _ candidates: [String: InjectionEvent], state: StashState, regimen: Regimen,
        generation: String, activatedAt: Date
    ) -> [String: InjectionEvent] {
        var corrected = candidates
        for (key, var event) in candidates where event.adjustment == .none {
            if let prior = state.intakes.first(where: {
                $0.id == key || $0.eventAliases.contains(event.id)
                    || (!key.hasPrefix("individual/") && !$0.id.hasPrefix("individual/")
                        && $0.regimenID == regimen.id && $0.scheduledAt == event.scheduledAt)
            }) {
                if let successor = prior.supersededByGenerationID,
                    successor == generation || event.scheduledAt <= activatedAt {
                    corrected[key] = nil
                } else if prior.lastAdjustment != .none {
                    event.adjustment = prior.lastAdjustment
                    corrected[key] = event
                }
            }
        }
        return corrected
    }

    private func actualDate(_ event: InjectionEvent) -> Date {
        if case .moved(let date) = event.adjustment { return date }
        return event.scheduledAt
    }
}
