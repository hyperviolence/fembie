import Foundation

extension StashWholeUnitAllocator {
    /// Enumerate whole-unit choices, then fill the residual with explicitly divisible stock.
    /// Comparing complete solutions preserves FEFO even when the earliest lot is divisible.
    nonisolated func allocateMixedUnits(milligrams: Double, lots: [StashLot], remaining: [UUID: Double]) -> Result {
        let whole = lots.filter { !$0.permitsFractionalUnits }
        let fractional = lots.filter(\.permitsFractionalUnits)
        var budget = 100_000
        var choices: [UUID: Double] = [:]
        var best: [UUID: Double]?

        func consider(_ needed: Double) {
            var candidate = choices
            var residual = needed
            for lot in fractional where residual > 0.000_000_1 {
                let used = min(remaining[lot.id] ?? 0, residual / lot.concentration)
                candidate[lot.id] = used
                residual -= used * lot.concentration
            }
            guard residual <= 0.000_000_1 else { return }
            if let current = best {
                for lot in lots {
                    let difference = (candidate[lot.id] ?? 0) - (current[lot.id] ?? 0)
                    if abs(difference) > 0.000_000_1 {
                        if difference > 0 { best = candidate }
                        return
                    }
                }
            } else {
                best = candidate
            }
        }

        func search(_ index: Int, _ needed: Double) {
            guard budget > 0 else { return }
            budget -= 1
            guard index < whole.count else {
                consider(needed)
                return
            }
            let lot = whole[index]
            let maximum = min(remaining[lot.id] ?? 0, needed / lot.concentration)
            guard maximum.isFinite, maximum <= 100_000 else {
                budget = 0
                return
            }
            for count in stride(from: Int((maximum + 0.000_000_1).rounded(.down)), through: 0, by: -1) {
                choices[lot.id] = count == 0 ? nil : Double(count)
                search(index + 1, max(0, needed - Double(count) * lot.concentration))
                if budget <= 0 { return }
            }
            choices[lot.id] = nil
        }

        search(0, milligrams)
        return Result(quantities: budget > 0 ? best : nil, searchExhausted: budget <= 0)
    }
}
