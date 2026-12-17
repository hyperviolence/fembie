import Foundation

/// Shared chronological FEFO allocation. Lots can never fund an intake preceding their opening.
nonisolated struct StashAllocator: Sendable {
    func allocate(lots: [StashLot], intakes: [StashIntake]) -> StashAllocation {
        var result = StashAllocation(
            remaining: Dictionary(uniqueKeysWithValues: lots.map { ($0.id, $0.openingQuantity) }))
        let orderedLots = lots.sorted {
            if $0.expiresAt != $1.expiresAt { return $0.expiresAt < $1.expiresAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let orderedIntakes = intakes.filter(\.isActive).sorted {
            if $0.administeredAt != $1.administeredAt { return $0.administeredAt < $1.administeredAt }
            return $0.id < $1.id
        }
        for intake in orderedIntakes { debit(intake, lots: orderedLots, result: &result) }
        return result
    }

    private func debit(_ intake: StashIntake, lots orderedLots: [StashLot], result: inout StashAllocation) {
        var needed = intake.milligrams
        let matching = orderedLots.filter {
            ($0.removedAt.map({ intake.administeredAt < $0 }) ?? true) && $0.product == intake.product
                && $0.addedAt < intake.administeredAt
                && intake.administeredAt < $0.expiresAt
        }
        if !matching.isEmpty && matching.allSatisfy({ $0.quantity(for: needed) == nil }) {
            result.incompatible.insert(intake.id)
        }
        if allocateWholeUnits(intake, lots: matching, result: &result) { return }
        for lot in matching where needed > 0.000_000_1 {
            let quantity = needed / lot.concentration
            let available = result.remaining[lot.id] ?? 0
            let used: Double
            if lot.quantityUnit == .units, !lot.permitsFractionalUnits {
                used = min((quantity + 0.000_000_1).rounded(.down), available.rounded(.down))
            } else {
                used = min(quantity, available)
            }
            result.remaining[lot.id] = available - used
            result.allocations[intake.id, default: [:]][lot.id] = used
            needed -= used * lot.concentration
        }
        if needed > 0.000_000_1 { result.deficits[intake.id] = needed }
    }

    private func allocateWholeUnits(
        _ intake: StashIntake, lots: [StashLot],
        result: inout StashAllocation
    ) -> Bool { guard intake.product.form == .oralProgesterone else { return false }
        let units = StashWholeUnitAllocator().allocate(
            milligrams: intake.milligrams, lots: lots, remaining: result.remaining)
        if units.searchExhausted { result.incompatible.insert(intake.id) }
        if let allocation = units.quantities {
            result.incompatible.remove(intake.id)
            for (id, quantity) in allocation {
                result.remaining[id, default: 0] -= quantity
            }
            result.allocations[intake.id] = allocation
            return true
        }
        return false
    }

}
