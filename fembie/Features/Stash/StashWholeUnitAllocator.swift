import Foundation

/// Bounded exact combination search preserves whole units while preferring FEFO choices.
nonisolated struct StashWholeUnitAllocator: Sendable {
    struct Result: Sendable {
        var quantities: [UUID: Double]?
        var searchExhausted = false
    }

    func allocate(milligrams: Double, lots: [StashLot], remaining: [UUID: Double]) -> Result {
        let usable = lots.filter { (remaining[$0.id] ?? 0) > 0 }
        guard usable.count <= 128 else { return Result(searchExhausted: true) }
        if usable.contains(where: \.permitsFractionalUnits) {
            return allocateMixedUnits(milligrams: milligrams, lots: usable, remaining: remaining)
        }
        var budget = 100_000
        var choices: [UUID: Double] = [:]
        func search(_ index: Int, _ needed: Double) -> Bool {
            if abs(needed) < 0.000_000_1 { return true }
            guard index < usable.count, budget > 0 else { return false }
            budget -= 1
            let lot = usable[index]
            let available = remaining[lot.id] ?? 0
            let maximum = min(available, needed / lot.concentration)
            if lot.permitsFractionalUnits {
                choices[lot.id] = maximum
                if search(index + 1, needed - maximum * lot.concentration) { return true }
                choices[lot.id] = nil
                return search(index + 1, needed)
            }
            guard maximum.isFinite, maximum <= 100_000 else {
                budget = 0
                return false
            }
            for count in stride(from: Int((maximum + 0.000_000_1).rounded(.down)), through: 0, by: -1) {
                choices[lot.id] = count == 0 ? nil : Double(count)
                if search(index + 1, needed - Double(count) * lot.concentration) { return true }
                if budget <= 0 { return false }
            }
            choices[lot.id] = nil
            return false
        }
        let found = search(0, milligrams)
        return Result(quantities: found ? choices : nil, searchExhausted: budget <= 0)
    }
}
