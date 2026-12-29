import Foundation

extension RegimenViewModel {
    /// Side-bearing separate records retain their original storage and scheduling identity.
    var allEvents: [InjectionEvent] {
        let nested = regimens.flatMap(\.injectionEvents)
        let nestedIDs = Set(nested.map(\.id))
        return nested + separateInjectionEvents.filter { !nestedIDs.contains($0.id) }
    }

    func regimenWithSideHistory(id: UUID) -> Regimen? {
        guard var regimen = regimens.first(where: { $0.id == id }) else { return nil }
        regimen.injectionEvents = allEvents.filter { $0.regimenID == id }
        return regimen
    }

    var recurringRegimens: [Regimen] { regimens.filter(\.isRecurring) }
    var activeRegimens: [Regimen] { regimens.filter { $0.isEffective(at: now) } }
    var savedRegimen: Regimen? {
        editingRegimenID.flatMap { id in regimens.first { $0.id == id } }
            ?? activeRegimens.last ?? recurringRegimens.last(where: { $0.effectiveFrom <= now })
            ?? recurringRegimens.first
    }
    var isEditing: Bool { editingRegimenID != nil }
    var visibleEvents: [InjectionEvent] {
        let events = allEvents.sorted { $0.scheduledAt < $1.scheduledAt }
        let past = events.filter { $0.scheduledAt <= now }
        let future = events.filter { $0.scheduledAt > now }
        return Array(past.suffix(pastCount)) + Array(future.prefix(futureCount))
    }
    var hasMorePast: Bool {
        allEvents.filter { $0.scheduledAt <= now }.count > pastCount
    }
    var hasMoreFuture: Bool {
        allEvents.filter { $0.scheduledAt > now }.count > futureCount
    }
    var regimenTitle: String {
        guard let savedRegimen else { return "Saved regimen" }
        if savedRegimen.effectiveFrom > now { return "Upcoming regimen" }
        if let until = savedRegimen.effectiveUntil, until <= now { return "Ended regimen" }
        return "Current regimen"
    }

    var supportsInjectionSides: Bool {
        selectedSubstance == .estradiol && (selectedRoute == .intramuscular || selectedRoute == .subcutaneous)
    }

    func canRecordInjectionSide(for event: InjectionEvent) -> Bool {
        guard let regimen = regimens.first(where: { $0.id == event.regimenID }) else { return false }
        return regimen.supportsInjectionSides && (regimen.firstInjectionSide != nil || event.injectionSide != nil)
    }

    func suggestedInjectionSide(for event: InjectionEvent) -> InjectionSide? {
        guard let regimen = regimenWithSideHistory(id: event.regimenID),
              event.adjustment != .skipped else { return nil }
        let date: Date
        if case .moved(let actualAt) = event.adjustment { date = actualAt } else {
            date = min(event.scheduledAt, now)
        }
        return event.injectionSide ?? InjectionSideRotation.nextSide(
            in: regimen, now: now, through: date, excluding: event.id)
    }

    @discardableResult
    func setAdjustment(eventID: UUID, to adjustment: InjectionAdjustment,
                       injectionSide: InjectionSide? = nil,
                       preserveConfirmationTime: Bool = true) async -> Bool {
        guard hasLoaded, !isBusy, let event = allEvents.first(where: { $0.id == eventID }),
              let regimenIndex = regimens.firstIndex(where: { $0.id == event.regimenID }),
              let history = regimenWithSideHistory(id: event.regimenID) else { return false }
        refreshTime()
        var updated = event
        if adjustment == .confirmed && preserveConfirmationTime {
            if case .moved(let actualAt) = event.adjustment, actualAt <= now {
                updated.adjustment = event.adjustment
            } else if event.scheduledAt > now {
                updated.adjustment = .moved(actualAt: now)
            } else {
                updated.adjustment = .confirmed
            }
        } else {
            updated.adjustment = adjustment
        }
        if history.supportsInjectionSides {
            let knownSide = injectionSide ?? event.injectionSide
            if InjectionSideRotation.actualDate(of: updated, now: now) != nil {
                updated.injectionSide = knownSide ?? InjectionSideRotation.nextSide(
                    in: history, now: now, through: InjectionSideRotation.actualDate(of: updated, now: now),
                    excluding: eventID)
            } else if let injectionSide {
                updated.injectionSide = injectionSide
            }
        }
        guard event.adjustment != updated.adjustment || event.injectionSide != updated.injectionSide else {
            return true
        }
        let eventIndex = regimens[regimenIndex].injectionEvents.firstIndex(where: { $0.id == eventID })
        return await persistInjectionChange(updated, regimenIndex: regimenIndex, eventIndex: eventIndex)
    }

}
