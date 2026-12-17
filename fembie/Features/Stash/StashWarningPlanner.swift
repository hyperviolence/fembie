import Foundation

nonisolated struct StashWarningPlanner: Sendable {
    func warnings(state: StashState, forecast: StashForecastResult, calendar: Calendar = .current)
        -> [StashWarning] {
        var warnings: [StashWarning] = []
        for (product, date) in forecast.firstUncoveredByProduct {
            let anchor = shortageAnchor(product: product, date: date, state: state, forecast: forecast)
            guard let notifyAt = state.preferences.depletionLead.date(before: anchor, calendar: calendar)
            else { continue }
            let revision = state.lots.filter {
                $0.product == product && $0.openingQuantity > 0 && $0.expiresAt > $0.addedAt
            }.map { $0.id.uuidString }.sorted().joined(separator: ";")
            let identity = "depletion|\(product.form.rawValue)|\(product.formulation)|\(revision)"
            warnings.append(
                StashWarning(
                    id: StashWarning.identifierPrefix
                        + StashScheduleBinding.generation(configuration: identity, predecessor: nil),
                    title: forecast.incompatibleProducts.contains(product)
                        ? "Stash estimate unavailable" : "Stash running low",
                    message: forecast.incompatibleProducts.contains(product)
                        ? "\(product.formulation): check matching concentration, units, and whole-unit " +
                            "strength."
                        : "\(product.formulation): estimated first uncovered intake " +
                            "\(anchor.formatted(date: .abbreviated, time: .shortened)). " +
                            "Assumed doses count toward usage.",
                    notifyAt: notifyAt,
                    rearmsDeliveredEpisode: canRearm(product, at: notifyAt, state: state, forecast: forecast)))
        }
        if state.preferences.expiryWarningsEnabled {
            for lot in state.lots where lot.removedAt == nil && (forecast.current.remaining[lot.id] ?? 0) > 0 {
                guard let zone = TimeZone(identifier: lot.expiryTimeZone) else { continue }
                var lotCalendar = calendar
                lotCalendar.timeZone = zone
                guard
                    let notifyAt = state.preferences.expiryLead.date(
                        before: lot.expiresAt, calendar: lotCalendar)
                else { continue }
                let format = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone)
                let lastDay = lot.expiresAt.addingTimeInterval(-1).formatted(format)
                warnings.append(
                    StashWarning(
                        id: StashWarning.identifierPrefix
                            + "expiry.\(lot.id).\(lot.expiresAt.timeIntervalSinceReferenceDate)",
                        title: "Stash expiry warning",
                        message:
                            "\(lot.name): best before \(lastDay). Expired stock does not cover later " +
                                "intakes.",
                        notifyAt: notifyAt))
            }
        }
        return warnings.sorted {
            if $0.notifyAt != $1.notifyAt { return $0.notifyAt < $1.notifyAt }
            return $0.id < $1.id
        }
    }

    private func canRearm(
        _ product: StashProduct, at notifyAt: Date, state: StashState, forecast: StashForecastResult
    ) -> Bool {
        guard let now = forecast.evaluatedAt, notifyAt > now,
            !forecast.incompatibleProducts.contains(product) else { return false }
        // Past deficits remain historical facts; recovered usable stock defines the new window.
        return state.lots.contains {
            $0.product == product && $0.removedAt == nil && $0.addedAt <= now && $0.expiresAt > now
                && (forecast.current.remaining[$0.id] ?? 0) > 0.000_000_1
        }
    }

    private func shortageAnchor(
        product: StashProduct, date: Date, state: StashState,
        forecast: StashForecastResult
    ) -> Date {
        let lots = state.lots.filter { $0.product == product }
        let now = forecast.evaluatedAt ?? .distantPast
        let available = lots.filter { $0.removedAt == nil && $0.addedAt <= now && $0.expiresAt > now }
            .reduce(0) { $0 + (forecast.current.remaining[$1.id] ?? 0) * $1.concentration }
        guard available <= 0.000_000_1 else { return date }
        let revisionDate =
            lots.filter { $0.openingQuantity > 0 && $0.expiresAt > $0.addedAt }
            .map(\.addedAt).max() ?? .distantPast
        let shortage = state.intakes.filter {
            $0.product == product && $0.isActive && $0.administeredAt >= revisionDate
                && forecast.current.deficits[$0.id] != nil
        }.map(\.administeredAt).min()
        return min(date, shortage ?? date)
    }

}
