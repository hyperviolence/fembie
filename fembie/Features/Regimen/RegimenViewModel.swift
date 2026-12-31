import Foundation
import Observation

@MainActor
@Observable
final class RegimenViewModel {
    var selectedSubstance: RegimenSubstance = .estradiol {
        didSet {
            guard selectedSubstance != oldValue else { return }
            selectedRoute = selectedSubstance == .progesterone ? .oral
                : EsterRoutes.getRoutes(ester: selectedEster).first ?? .intramuscular
            dose = ""
        }
    }
    var selectedEster: EstradiolType = .estradiolEnanthate {
        didSet {
            if selectedSubstance == .progesterone {
                selectedRoute = .oral
            } else if selectedEster == .estradiolValerate {
                selectedRoute = .intramuscular
            } else if let route = EsterRoutes.getRoutes(ester: selectedEster).first {
                selectedRoute = route
            }
        }
    }
    var selectedRoute: EstradiolRoute = .intramuscular
    var tracksInjectionSides = false
    var firstInjectionSide: InjectionSide = .left
    var selectedColor: RegimenColor?
    var dose = ""
    var interval = ""
    var intervalUnit: RegimenIntervalUnit = .days {
        didSet {
            guard intervalUnit != oldValue, let value = parseNumber(interval) else { return }
            let converted = value * Double(oldValue.rawValue) / Double(intervalUnit.rawValue)
            guard converted.isFinite else { return }
            interval = converted.formatted(.number.locale(locale).grouping(.never)
                .precision(.significantDigits(1...15)))
        }
    }
    var firstInjection: Date
    var hasEffectiveUntil = false
    var effectiveUntil: Date
    var showAlert = false
    private(set) var alertMessage = ""
    private(set) var loadError: String?
    private(set) var regimens: [Regimen] = []
    private(set) var separateInjectionEvents: [InjectionEvent] = []
    private(set) var editingRegimenID: UUID?
    private(set) var isBusy = false
    private(set) var hasLoaded = false
    private(set) var now: Date
    private(set) var pastCount = 2
    private(set) var futureCount = 1

    @ObservationIgnored private let repository: any TrackingRepository
    @ObservationIgnored private let clock: @MainActor () -> Date
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private let schedule = InjectionSchedule()
    init(repository: any TrackingRepository, locale: Locale = .current,
         clock: @escaping @MainActor () -> Date = { Date() }) {
        self.repository = repository
        self.locale = locale
        self.clock = clock
        let now = clock()
        self.now = now
        firstInjection = now
        effectiveUntil = now.addingTimeInterval(90 * 86_400)
    }

    func refreshTime() { now = clock() }
    func load() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        refreshTime()
        do {
            let separate = try await repository.injectionEvents().filter { $0.injectionSide != nil }
            var loaded: [Regimen] = []
            for saved in try await repository.regimens() {
                let repair = RegimenScheduleRepair.restoringScheduledDates(in: saved)
                let repaired = repair ?? saved
                let extended = try schedule.extending(repaired, through: schedule.horizon(for: repaired, now: now))
                if repair != nil || extended.injectionEvents.count != saved.injectionEvents.count {
                    try await repository.save(extended)
                }
                loaded.append(extended)
            }
            separateInjectionEvents = separate
            regimens = loaded.sorted { $0.effectiveFrom < $1.effectiveFrom }
            loadError = nil
            hasLoaded = true
        } catch {
            loadError = "Could not load your regimens: \(error.localizedDescription)"
            hasLoaded = false
        }
    }

    func resetData() async throws {
        guard !isBusy else { throw CocoaError(.fileWriteUnknown) }
        isBusy = true
        defer { isBusy = false }
        try await repository.resetRegimenData()
        regimens = []
        separateInjectionEvents = []
        beginAddingRegimen()
        pastCount = 2
        futureCount = 1
        loadError = nil
        hasLoaded = true
    }

    @discardableResult
    func saveRegimen() async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        refreshTime()
        do {
            let wasEditing = isEditing
            let draft = try makeDraft()
            let regimen = try schedule.extending(draft, through: schedule.horizon(for: draft, now: now))
            try await repository.save(regimen)
            if let index = regimens.firstIndex(where: { $0.id == regimen.id }) {
                regimens[index] = regimen
            } else {
                regimens.append(regimen)
            }
            regimens.sort { $0.effectiveFrom < $1.effectiveFrom }
            editingRegimenID = regimen.id
            loadError = nil
            hasLoaded = true
            present(wasEditing ? "Regimen updated successfully." : "Regimen added successfully.")
            return true
        } catch {
            present("Could not save regimen: \(error.localizedDescription)")
            return false
        }
    }

    /// Saves standalone treatment metadata and exactly one event, with no recurrence.
    func addStandaloneDose(ester: EstradiolType, route: EstradiolRoute, date: Date,
                           doseText: String, color: RegimenColor?,
                           substance: RegimenSubstance = .estradiol, injectionSide: InjectionSide? = nil) async throws {
        guard !isBusy, hasLoaded else { throw CocoaError(.fileWriteUnknown) }
        guard substance == .progesterone ? route == .oral :
                (EsterRoutes.getRoutes(ester: ester).contains(route)
                 && LevelsPredictionCalculator.model(ester: ester.displayName, route: route) != nil) else {
            throw LevelsPredictionError.unsupportedRegimen
        }
        guard let amount = parseNumber(doseText), amount.isFinite, amount > 0 else {
            throw RegimenValidationError.invalidDose
        }
        refreshTime()
        var treatment = try Regimen(id: UUID(),
                                    ester: substance == .progesterone
                                        ? RegimenSubstance.progesteroneFormulation : ester.displayName,
                                    doseMilligramsOfEster: amount,
                                    route: route, intervalHours: 24, effectiveFrom: date, effectiveUntil: nil,
                                    timeZoneIdentifier: TimeZone.current.identifier, color: color,
                                    substance: substance == .progesterone ? .progesterone : nil)
        treatment.firstInjectionSide = injectionSide
        treatment.individualDoseOnly = true
        treatment.injectionEvents = [
            InjectionEvent(id: UUID(), regimenID: treatment.id, scheduledAt: date,
                           doseMilligramsOfEster: amount, adjustment: date <= now ? .confirmed : .none,
                           isIndividual: true, injectionSide: date <= now ? injectionSide : nil)
        ]
        try treatment.validate()
        isBusy = true
        defer { isBusy = false }
        try await repository.save(treatment)
        regimens.append(treatment)
        regimens.sort { $0.effectiveFrom < $1.effectiveFrom }
        let allEvents = self.allEvents
        if date <= now {
            pastCount = max(pastCount, allEvents.filter { $0.scheduledAt >= date && $0.scheduledAt <= now }.count)
        } else {
            futureCount = max(futureCount, allEvents.filter { $0.scheduledAt > now && $0.scheduledAt <= date }.count)
        }
    }

    /// Adds a single administration without changing the recurrence or other doses.
    func addIndividualDose(regimenID: UUID, date: Date, doseText: String,
                           injectionSide: InjectionSide? = nil) async throws {
        guard !isBusy, hasLoaded,
              let index = regimens.firstIndex(where: { $0.id == regimenID }) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard let amount = parseNumber(doseText), amount.isFinite, amount > 0 else {
            throw RegimenValidationError.invalidDose
        }
        refreshTime()
        let history = regimenWithSideHistory(id: regimenID) ?? regimens[index]
        let suggestedSide = InjectionSideRotation.nextSide(in: history, now: now, through: date)
        let event = InjectionEvent(id: UUID(), regimenID: regimenID, scheduledAt: date,
                                   doseMilligramsOfEster: amount,
                                   adjustment: date <= now ? .confirmed : .none,
                                   isIndividual: true,
                                   injectionSide: injectionSide ?? (date <= now ? suggestedSide : nil))
        try event.validate(for: regimenID)
        var updated = regimens[index]
        guard updated.injectionEvents.count < InjectionSchedule.maximumEventCount else {
            throw RegimenValidationError.tooManyEvents
        }
        updated.injectionEvents.append(event)
        try updated.validate()
        updated.injectionEvents.sort { $0.scheduledAt < $1.scheduledAt }
        isBusy = true
        defer { isBusy = false }
        try await repository.save(updated)
        regimens[index] = updated
        // Reveal the added dose even when its date is outside the initial visible page.
        let allEvents = self.allEvents
        if date <= now {
            pastCount = max(pastCount, allEvents.filter { $0.scheduledAt >= date && $0.scheduledAt <= now }.count)
        } else {
            futureCount = max(futureCount, allEvents.filter { $0.scheduledAt > now && $0.scheduledAt <= date }.count)
        }
    }
}

extension RegimenViewModel {
    /// Commits either storage shape before publishing any visible event change.
    func persistInjectionChange(_ event: InjectionEvent, regimenIndex: Int, eventIndex: Int?) async -> Bool {
        isBusy = true
        defer { isBusy = false }
        do {
            if let eventIndex {
                var updated = regimens[regimenIndex]
                updated.injectionEvents[eventIndex] = event
                try updated.validate()
                try await repository.save(updated)
                regimens[regimenIndex] = updated
            } else {
                try await repository.save(event)
                if let index = separateInjectionEvents.firstIndex(where: { $0.id == event.id }) {
                    separateInjectionEvents[index] = event
                }
            }
            return true
        } catch {
            present("Could not save dose change: \(error.localizedDescription). Your previous status is unchanged.")
            return false
        }
    }

    func deleteRegimen(_ regimen: Regimen) async {
        guard !isBusy, regimens.contains(where: { $0.id == regimen.id }) else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await repository.deleteRegimen(id: regimen.id)
            regimens.removeAll { $0.id == regimen.id }
            separateInjectionEvents.removeAll { $0.regimenID == regimen.id }
            if editingRegimenID == regimen.id { beginAddingRegimen() }
            present("Regimen deleted.")
        } catch {
            present("Could not delete regimen: \(error.localizedDescription)")
        }
    }
    func showMorePast() { pastCount += 3 }
    func showMoreFuture() async {
        guard !isBusy, let regimen = savedRegimen else { return }
        let available = allEvents.filter { $0.scheduledAt > now }.count
        if available > futureCount {
            futureCount += 3
            return
        }
        guard let last = regimen.injectionEvents.last(where: { !$0.isIndividual }),
              regimen.injectionEvents.count < InjectionSchedule.maximumEventCount else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let extraCount = min(3, InjectionSchedule.maximumEventCount - regimen.injectionEvents.count)
            let end = last.scheduledAt.addingTimeInterval(Double(extraCount) * regimen.intervalHours * 3_600)
            let extended = try schedule.extending(regimen, through: end)
            try await repository.save(extended)
            if let index = regimens.firstIndex(where: { $0.id == extended.id }) { regimens[index] = extended }
            futureCount += 3
        } catch { present("Could not extend the schedule: \(error.localizedDescription)") }
    }
    private func present(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

// Form state, editing, and validation share the observable model’s stored properties.
extension RegimenViewModel {
    var validationMessage: String? {
        do {
            let draft = try makeDraft()
            _ = try schedule.eventCount(for: draft, through: schedule.horizon(for: draft, now: now))
            return nil
        } catch { return error.localizedDescription }
    }
    var canSave: Bool { !isBusy && validationMessage == nil }
    func beginAddingRegimen() {
        editingRegimenID = nil
        selectedColor = nil
        tracksInjectionSides = false
        firstInjectionSide = .left
        selectedSubstance = .estradiol
        selectedEster = .estradiolEnanthate
        selectedRoute = .intramuscular
        dose = ""
        interval = ""
        intervalUnit = .days
        firstInjection = now
        hasEffectiveUntil = false
        effectiveUntil = now.addingTimeInterval(90 * 86_400)
    }

    func beginEditing(_ regimen: Regimen) {
        editingRegimenID = regimen.id
        selectedSubstance = regimen.treatment
        selectedColor = regimen.color
        selectedEster = EstradiolType.allCases.first { $0.displayName == regimen.ester } ?? .estradiolEnanthate
        selectedRoute = regimen.route
        tracksInjectionSides = regimen.firstInjectionSide != nil
        firstInjectionSide = regimen.firstInjectionSide ?? .left
        dose = regimen.doseMilligramsOfEster.formatted(.number.locale(locale).grouping(.never))
        intervalUnit = .days
        interval = (regimen.intervalHours / 24).formatted(.number.locale(locale).grouping(.never)
            .precision(.significantDigits(1...15)))
        firstInjection = regimen.effectiveFrom
        hasEffectiveUntil = regimen.effectiveUntil != nil
        effectiveUntil = regimen.effectiveUntil ?? regimen.effectiveFrom.addingTimeInterval(90 * 86_400)
    }

    private func makeDraft() throws -> Regimen {
        // Preserve imported unsupported EUn routes until a supported route is selected.
        if selectedSubstance == .estradiol, selectedEster == .estradiolUndecyclate,
           LevelsPredictionCalculator.model(ester: selectedEster.displayName, route: selectedRoute) == nil {
            throw LevelsPredictionError.unsupportedRegimen
        }
        guard let dose = parseNumber(dose) else { throw RegimenValidationError.invalidDose }
        guard let intervalValue = parseNumber(interval) else { throw RegimenValidationError.invalidInterval }
        let id = editingRegimenID ?? UUID()
        var draft = try Regimen(id: id,
            ester: selectedSubstance == .progesterone
                ? RegimenSubstance.progesteroneFormulation : selectedEster.displayName,
            doseMilligramsOfEster: dose,
            route: selectedRoute, intervalHours: intervalValue * Double(intervalUnit.rawValue),
            effectiveFrom: firstInjection, effectiveUntil: hasEffectiveUntil ? effectiveUntil : nil,
            timeZoneIdentifier: TimeZone.current.identifier, color: selectedColor,
            substance: selectedSubstance == .progesterone ? .progesterone : nil)
        draft.firstInjectionSide = draft.supportsInjectionSides && tracksInjectionSides ? firstInjectionSide : nil
        let existing = regimens.first(where: { $0.id == id })
        if let existing, !draft.supportsInjectionSides,
           existing.hasInjectionSideMetadata || separateInjectionEvents.contains(where: { $0.regimenID == id }) {
            throw RegimenValidationError.injectionHistoryConflict
        }
        // A schedule rewrite must never discard explicitly recorded side history.
        if let existing, existing.injectionEvents.contains(where: { $0.injectionSide != nil }),
           existing.effectiveFrom != draft.effectiveFrom || existing.intervalHours != draft.intervalHours ||
            existing.injectionEvents.contains(where: { event in
                event.injectionSide != nil && (draft.effectiveUntil.map { event.scheduledAt >= $0 } ?? false)
            }) {
            throw RegimenValidationError.injectionHistoryConflict
        }
        if let existing,
           existing.effectiveFrom == draft.effectiveFrom, existing.intervalHours == draft.intervalHours {
            draft.injectionEvents = existing.injectionEvents.filter { event in
                !event.isIndividual && (draft.effectiveUntil.map { event.scheduledAt < $0 } ?? true)
            }.map { event in
                var updated = InjectionEvent(id: event.id, regimenID: event.regimenID,
                    scheduledAt: event.scheduledAt, doseMilligramsOfEster: dose)
                updated.adjustment = event.adjustment
                updated.injectionSide = event.injectionSide
                return updated
            }
        }
        // Individual doses retain their recorded amount and time across recurrence edits.
        draft.injectionEvents += regimens.first(where: { $0.id == id })?.injectionEvents.filter(\.isIndividual) ?? []
        return draft
    }

    private func parseNumber(_ input: String) -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        let parts = text.components(separatedBy: separator)
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }),
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let strategy = FloatingPointParseStrategy(
            format: FloatingPointFormatStyle<Double>.number.locale(locale), lenient: false)
        return try? strategy.parse(text)
    }
}
