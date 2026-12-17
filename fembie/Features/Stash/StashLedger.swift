import Foundation

/// Reconciles persisted identities, never a sum of mutable historical regimen doses.
nonisolated struct StashLedger: Sendable {
    func reconciling(
        _ original: StashState, regimens: [Regimen], events: [InjectionEvent],
        now: Date
    ) throws -> StashState {
        try original.validate()
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw StashError.invalidData }
        var state = original
        // A reset has no stock opening yet; wait for its first lot before opening a schedule generation.
        guard !state.lots.isEmpty else { return state }
        let owners = Set(regimens.map(\.id))
        for index in state.bindings.indices where !owners.contains(state.bindings[index].regimenID) {
            if state.bindings[index].closedAt == nil {
                state.bindings[index].closedAt = max(now, state.bindings[index].activatedAt)
            }
        }
        for regimen in regimens {
            guard let product = StashProduct.matching(regimen) else { continue }
            let binding = binding(for: regimen, state: &state, now: now)
            let context = StashReconciliationContext(
                regimen: regimen, binding: binding, product: product, now: now)
            try reconcileRegimen(context, events: events, state: &state)
        }
        try state.validate()
        return state
    }

    private func binding(for regimen: Regimen, state: inout StashState, now: Date) -> StashScheduleBinding {
        let configuration = StashScheduleBinding.revision(of: regimen)
        let candidates = state.bindings.filter { $0.regimenID == regimen.id }
        let matching = candidates.filter { $0.closedAt == nil && $0.configuration == configuration }
        let open = candidates.filter { $0.closedAt == nil }
        let predecessors = Set(candidates.compactMap(\.predecessorID))
        let leaves = candidates.filter { !predecessors.contains($0.id) }
        let previous = (matching.isEmpty ? (open.isEmpty ? leaves : open) : matching).max {
            if $0.activatedAt != $1.activatedAt { return $0.activatedAt < $1.activatedAt }
            return $0.id < $1.id
        }
        if let previous, previous.closedAt == nil, previous.configuration == configuration { return previous }
        for index in state.bindings.indices where state.bindings[index].regimenID == regimen.id {
            if state.bindings[index].closedAt == nil {
                state.bindings[index].closedAt = max(now, state.bindings[index].activatedAt)
            }
        }
        let epochOpening = state.resetAt.flatMap { reset in
            state.lots.filter { $0.resetBoundary == reset }.map(\.addedAt).min()
        }
        let floor = epochOpening != nil
            && (state.reconciliationFloor ?? .distantPast) <= (state.resetAt ?? .distantPast)
            ? epochOpening : state.reconciliationFloor
        let opening = max(floor ?? .distantPast, state.lots.map(\.addedAt).min() ?? now)
        let binding = StashScheduleBinding(
            id: StashScheduleBinding.generation(configuration: configuration, predecessor: previous?.id),
            predecessorID: previous?.id, configuration: configuration, regimenID: regimen.id,
            activatedAt: previous == nil ? opening : max(now, opening))
        state.bindings.append(binding)
        return binding
    }

    private func reconcileRegimen(
        _ context: StashReconciliationContext, events: [InjectionEvent],
        state: inout StashState
    ) throws {
        let regimen = context.regimen
        let binding = context.binding
        let generated = try occurrences(regimen: regimen, binding: binding, state: state, now: context.now)
        var byIdentity: [String: InjectionEvent] = [:]
        for event in generated + regimen.injectionEvents + events where event.regimenID == regimen.id {
            byIdentity[StashScheduleBinding.intakeID(event, regimen: regimen, generation: binding.id)] = event
        }
        for event in byIdentity.values.sorted(by: { $0.scheduledAt < $1.scheduledAt }) {
            reconcile(event, context: context, state: &state)
        }
        if let index = state.bindings.firstIndex(where: { $0.id == binding.id }) {
            state.bindings[index].reconciledThrough = max(
                context.now, binding.reconciledThrough ?? binding.activatedAt)
        }
    }

    private func reconcile(
        _ event: InjectionEvent, context: StashReconciliationContext, state: inout StashState
    ) {
        let canonical = StashScheduleBinding.intakeID(
            event, regimen: context.regimen, generation: context.binding.id)
        let existing = state.intakes.firstIndex {
            $0.id == canonical || $0.eventAliases.contains(event.id)
                || (!canonical.hasPrefix("individual/") && !$0.id.hasPrefix("individual/")
                    && $0.regimenID == event.regimenID && $0.scheduledAt == event.scheduledAt)
        }
        if let existing, let successor = state.intakes[existing].supersededByGenerationID {
            state.intakes[existing].eventAliases.insert(event.id)
            if event.adjustment == .none {
                guard context.binding.id != successor, event.scheduledAt > context.binding.activatedAt else { return }
                // A genuinely future occurrence in a later revision can be scheduled again.
                state.intakes[existing].id = canonical
                state.intakes[existing].milligrams = event.doseMilligramsOfEster
                state.intakes[existing].product = context.product
            }
            state.intakes[existing].supersededByGenerationID = nil
        }
        if let existing, adoptPendingOccurrence(
            event, canonical: canonical, context: context, index: existing, state: &state) { return }
        let previous = existing.map { state.intakes[$0] }
        var event = event
        if let previous, previous.lastAdjustment != .none, event.adjustment == .none,
            !previous.eventAliases.contains(event.id) { event.adjustment = previous.lastAdjustment }
        let status = status(of: event, previous: previous, now: context.now)
        if let existing {
            state.intakes[existing].eventAliases.insert(event.id)
            state.intakes[existing].isActive = status.active
            if event.adjustment == .none, event.scheduledAt > context.now,
                previous?.lastAdjustment != InjectionAdjustment.none {
                state.intakes[existing].settledQuantity = false
            } else if status.active { state.intakes[existing].settledQuantity = true }
            if state.intakes[existing].lastAdjustment != event.adjustment {
                state.intakes[existing].administeredAt = status.date
            }
            state.intakes[existing].lastAdjustment = event.adjustment
            return
        }
        guard status.active || event.adjustment == .skipped, status.date > context.binding.activatedAt,
            state.lots.contains(where: { $0.addedAt < status.date })
        else { return }
        state.intakes.append(
            StashIntake(
                id: canonical, regimenID: context.regimen.id, eventAliases: [event.id],
                scheduledAt: event.scheduledAt, administeredAt: status.date, product: context.product,
                milligrams: event.adjustment == .none && !event.isIndividual
                    ? context.regimen.doseMilligramsOfEster : event.doseMilligramsOfEster,
                isActive: status.active,
                lastAdjustment: event.adjustment, resetBoundary: state.resetAt, settledQuantity: status.active))
    }

    /// Never-consumed future placeholders adopt the current prospective schedule; refunded history does not.
    private func adoptPendingOccurrence(
        _ event: InjectionEvent, canonical: String, context: StashReconciliationContext,
        index: Int, state: inout StashState
    ) -> Bool {
        guard !state.intakes[index].hasSettledQuantity, event.adjustment == .none,
            event.scheduledAt > context.binding.activatedAt else { return false }
        if !event.isIndividual && canonical.hasPrefix("individual/") {
            state.intakes[index].isActive = false
            state.intakes[index].supersededByGenerationID = context.binding.id
            state.intakes[index].eventAliases.insert(event.id)
            return true
        }
        state.intakes[index].id = canonical
        state.intakes[index].milligrams = event.isIndividual
            ? event.doseMilligramsOfEster : context.regimen.doseMilligramsOfEster
        state.intakes[index].product = context.product
        return false
    }

    private func status(of event: InjectionEvent, previous: StashIntake?, now: Date) -> (
        date: Date, active: Bool
    ) {
        switch event.adjustment {
        case .skipped: return (event.scheduledAt, false)
        case .moved(let date): return (date, date <= now)
        case .confirmed:
            if let previous, previous.lastAdjustment == .confirmed { return (previous.administeredAt, true) }
            return (min(event.scheduledAt, now), true)
        case .none:
            return (
                event.scheduledAt,
                event.scheduledAt <= now
                    || (previous?.isActive == true && previous?.lastAdjustment == InjectionAdjustment.none)
            )
        }
    }

    private func occurrences(
        regimen: Regimen, binding: StashScheduleBinding,
        state: StashState, now: Date
    ) throws -> [InjectionEvent] {
        guard regimen.isRecurring else { return [] }
        try regimen.validate()
        let seconds = regimen.intervalHours * 3600
        let lower = max(regimen.effectiveFrom, binding.reconciledThrough ?? binding.activatedAt)
        let upper = min(now, regimen.effectiveUntil ?? now)
        guard upper >= lower else { return [] }
        let first = max(0, ((lower.timeIntervalSince(regimen.effectiveFrom) / seconds).rounded(.down)))
        let last = (upper.timeIntervalSince(regimen.effectiveFrom) / seconds).rounded(.down)
        guard first.isFinite, last.isFinite, last - first <= 100_000,
            last < Double(Int.max)
        else { throw StashError.scheduleLimit }
        var result: [InjectionEvent] = []
        for index in Int(first)...Int(last) {
            let date = regimen.effectiveFrom.addingTimeInterval(Double(index) * seconds)
            if let until = regimen.effectiveUntil, date >= until { continue }
            var event = InjectionEvent(
                id: UUID(), regimenID: regimen.id, scheduledAt: date,
                doseMilligramsOfEster: regimen.doseMilligramsOfEster)
            let canonical = StashScheduleBinding.intakeID(event, regimen: regimen, generation: binding.id)
            if let previous = state.intakes.first(where: {
                $0.id == canonical || (!$0.id.hasPrefix("individual/")
                    && $0.regimenID == regimen.id && $0.scheduledAt == date)
            }),
                let alias = previous.eventAliases.sorted(by: { $0.uuidString < $1.uuidString }).first {
                event = InjectionEvent(
                    id: alias, regimenID: regimen.id, scheduledAt: date,
                    doseMilligramsOfEster: regimen.doseMilligramsOfEster,
                    adjustment: previous.lastAdjustment)
            }
            result.append(event)
        }
        return result
    }
}
