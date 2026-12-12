import Foundation

/// Kept independent of E2 models, E2 calibration, and turning-point notifications.
actor ProgesteronePredictionCalculator {
    func predict(regimens: [Regimen], now: Date, horizon: LevelsPredictionHorizon) throws -> [ProgesteronePoint] {
        let regimens = regimens.filter { $0.treatment == .progesterone }
        guard !regimens.isEmpty else { return [] }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw RegimenValidationError.invalidSchedule }
        for regimen in regimens { try regimen.validate() }
        let end = now.addingTimeInterval(Double(horizon.futureDays) * 86_400)
        let doses = try administrations(regimens: regimens, through: end)
        let first = (regimens.map(\.effectiveFrom) + doses.map(\.timestamp)).min() ?? now
        let start = horizon == .detail ? first : now.addingTimeInterval(-14 * 86_400)
        guard start <= end else { return [] }
        let timestamps = try Self.samples(start: start, end: end, now: now, doses: doses)
        return try Self.concentrations(doses: doses, at: timestamps, landmarks: Self.landmarks(doses: doses))
    }

    private func administrations(regimens: [Regimen], through end: Date) throws -> [ProgesteroneAdministration] {
        var doses: [ProgesteroneAdministration] = []
        for regimen in regimens {
            try Task.checkCancellation()
            let extended = try InjectionSchedule().extending(regimen, through: end)
            doses += extended.injectionEvents.compactMap { event in
                guard event.regimenID == regimen.id else { return nil }
                switch event.adjustment {
                case .skipped: return nil
                case .moved(let actualAt):
                    return ProgesteroneAdministration(timestamp: actualAt, milligrams: event.doseMilligramsOfEster)
                case .none, .confirmed:
                    return ProgesteroneAdministration(timestamp: event.scheduledAt,
                                                      milligrams: event.doseMilligramsOfEster)
                }
            }
        }
        guard doses.count <= InjectionSchedule.maximumEventCount else { throw RegimenValidationError.tooManyEvents }
        return doses.sorted {
            if $0.timestamp == $1.timestamp { return $0.milligrams < $1.milligrams }
            return $0.timestamp < $1.timestamp
        }
    }

    private static func landmarks(doses: [ProgesteroneAdministration]) -> Set<Date> {
        let peak = log(OralProgesteroneModel.fastRate / OralProgesteroneModel.slowRate)
            / (OralProgesteroneModel.fastRate - OralProgesteroneModel.slowRate)
        return Set(doses.flatMap { dose in
            [0, 0.5, peak, 2, 4, 8].map { dose.timestamp.addingTimeInterval($0 * 3_600) }
        })
    }

    private static func samples(start: Date, end: Date, now: Date,
                                doses: [ProgesteroneAdministration]) throws -> [Date] {
        // 15-minute chart grid; bound very long detail histories without losing dose/peak landmarks.
        let duration = end.timeIntervalSince(start)
        guard duration.isFinite, duration >= 0 else { throw RegimenValidationError.invalidSchedule }
        let step = max(900, ceil(duration / 50_000 / 900) * 900)
        let count = Int((duration / step).rounded(.down))
        var timestamps = Set((0...count).map { start.addingTimeInterval(Double($0) * step) })
        timestamps.insert(end)
        if (start...end).contains(now) { timestamps.insert(now) }
        let peakHours = log(OralProgesteroneModel.fastRate / OralProgesteroneModel.slowRate)
            / (OralProgesteroneModel.fastRate - OralProgesteroneModel.slowRate)
        for dose in doses {
            try Task.checkCancellation()
            for hours in [0, 0.5, 1, peakHours, 1.5, 2, 4, 8, 24] {
                let timestamp = dose.timestamp.addingTimeInterval(hours * 3_600)
                if (start...end).contains(timestamp) { timestamps.insert(timestamp) }
            }
        }
        return timestamps.sorted()
    }

    /// Linear superposition is an explicit app approximation, not repeat-dose evidence.
    private static func concentrations(doses: [ProgesteroneAdministration], at timestamps: [Date],
                                       landmarks: Set<Date>) throws
        -> [ProgesteronePoint] {
        var slowSum = 0.0
        var fastSum = 0.0
        var doseIndex = 0
        var previous = timestamps.first ?? .distantPast
        return try timestamps.map { timestamp in
            try Task.checkCancellation()
            let elapsed = timestamp.timeIntervalSince(previous) / 3_600
            slowSum *= exp(-OralProgesteroneModel.slowRate * elapsed)
            fastSum *= exp(-OralProgesteroneModel.fastRate * elapsed)
            while doseIndex < doses.count, doses[doseIndex].timestamp <= timestamp {
                let dose = doses[doseIndex]
                let hours = timestamp.timeIntervalSince(dose.timestamp) / 3_600
                let weight = dose.milligrams / 100
                slowSum += weight * exp(-OralProgesteroneModel.slowRate * hours)
                fastSum += weight * exp(-OralProgesteroneModel.fastRate * hours)
                doseIndex += 1
            }
            guard slowSum.isFinite, fastSum.isFinite, (slowSum - fastSum).isFinite else {
                throw RegimenValidationError.invalidDose
            }
            previous = timestamp
            let concentration = OralProgesteroneModel.baseline
                + OralProgesteroneModel.scale * max(0, slowSum - fastSum)
            guard concentration.isFinite else { throw RegimenValidationError.invalidDose }
            return ProgesteronePoint(timestamp: timestamp, nanogramsPerMilliliter: concentration,
                                     isDoseLandmark: landmarks.contains(timestamp))
        }
    }
}
