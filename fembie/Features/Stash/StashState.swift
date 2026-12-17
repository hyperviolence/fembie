import Foundation

nonisolated struct StashState: Codable, Equatable, Sendable {
    var lots: [StashLot] = []
    var bindings: [StashScheduleBinding] = []
    var intakes: [StashIntake] = []
    /// A restore/reset frontier prevents imported elapsed schedules consuming preserved stock.
    var reconciliationFloor: Date?
    var resetAt: Date?
    var preferences = StashPreferences()

    mutating func rebase(at date: Date) {
        reconciliationFloor = max(date, reconciliationFloor ?? date)
        for index in bindings.indices where bindings[index].closedAt == nil {
            bindings[index].closedAt = max(
                date, bindings[index].activatedAt, bindings[index].reconciledThrough ?? date)
        }
    }

    func validate() throws {
        guard Set(lots.map(\.id)).count == lots.count,
            Set(bindings.map(\.id)).count == bindings.count,
            Set(intakes.map(\.id)).count == intakes.count,
            lots.count <= 10_000, bindings.count <= 10_000, intakes.count <= 100_000
        else {
            throw StashError.invalidData
        }
        try preferences.validate()
        if let resetAt, !resetAt.timeIntervalSinceReferenceDate.isFinite { throw StashError.invalidData }
        for lot in lots { try lot.validate() }
        try validateIntakeOwnership()
        try validateBindings()
        if let reconciliationFloor, !reconciliationFloor.timeIntervalSinceReferenceDate.isFinite {
            throw StashError.invalidData
        }
    }

    private func validateIntakeOwnership() throws {
        var aliases: Set<UUID> = []
        var recurringOccurrences: Set<String> = []
        let generations = Dictionary(uniqueKeysWithValues: bindings.map { ($0.id, $0) })
        for intake in intakes { try intake.validate()
            guard aliases.isDisjoint(with: intake.eventAliases) else { throw StashError.invalidData }
            aliases.formUnion(intake.eventAliases)
            if let successor = intake.supersededByGenerationID {
                guard !intake.isActive, intake.lastAdjustment == .none,
                    !intake.id.hasPrefix("individual/"),
                    generations[successor]?.regimenID == intake.regimenID
                else { throw StashError.invalidData }
            }
            if intake.id.hasPrefix("individual/") {
                guard intake.eventAliases.contains(where: { intake.id == "individual/\($0)" }) else {
                    throw StashError.invalidData
                }
            } else {
                let components = intake.id.split(separator: "/")
                guard components.count == 2, let generation = generations[String(components[0])],
                    generation.regimenID == intake.regimenID,
                    let index = Double(components[1]), index.isFinite, index >= 0, index.rounded() == index,
                    String(index) == components[1],
                    recurringOccurrences.insert(
                        "\(intake.regimenID)|\(intake.scheduledAt.timeIntervalSinceReferenceDate)"
                    ).inserted
                else {
                    throw StashError.invalidData
                }
                let configuration = generation.configuration.split(separator: "|")
                guard configuration.count == 7,
                    let start = Double(configuration[4]), let hours = Double(configuration[5]),
                    start.isFinite, hours.isFinite, hours > 0,
                    Date(timeIntervalSinceReferenceDate: start).addingTimeInterval(index * (hours * 3600))
                        == intake.scheduledAt
                else { throw StashError.invalidData }
            }
        }
    }

    private func validateBindings() throws {
        let generations = Dictionary(uniqueKeysWithValues: bindings.map { ($0.id, $0) })
        for binding in bindings {
            guard
                binding.id
                    == StashScheduleBinding.generation(
                        configuration: binding.configuration, predecessor: binding.predecessorID),
                binding.configuration.hasPrefix(binding.regimenID.uuidString + "|"),
                binding.predecessorID.map({ generations[$0]?.regimenID == binding.regimenID }) ?? true,
                binding.reconciledThrough.map({
                    $0.timeIntervalSinceReferenceDate.isFinite && $0 >= binding.activatedAt
                }) ?? true,
                binding.activatedAt.timeIntervalSinceReferenceDate.isFinite,
                binding.closedAt.map({
                    $0.timeIntervalSinceReferenceDate.isFinite && $0 >= binding.activatedAt
                }) ?? true
            else { throw StashError.invalidData }
        }
    }

}
