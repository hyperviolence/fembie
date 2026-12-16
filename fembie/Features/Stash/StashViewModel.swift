import Foundation
import Observation

@MainActor
@Observable
final class StashViewModel {
    private(set) var state = StashState()
    private(set) var forecast = StashForecastResult(current: StashAllocation(remaining: [:]))
    private(set) var warnings: [StashWarning] = []
    private(set) var now = Date()
    private(set) var isBusy = false
    private(set) var errorMessage: String?
    private(set) var notificationMessage: String?
    @ObservationIgnored private let repository: any TrackingRepository
    @ObservationIgnored private let scheduler: any StashNotificationScheduling
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var permissionDenied = false

    var hasStarted: Bool {
        !state.lots.isEmpty || state.reconciliationFloor != nil || state.preferences.notificationsEnabled
    }
    var currentWarnings: [StashWarning] { warnings.filter { $0.notifyAt <= now } }
    var visibleLots: [StashLot] {
        state.lots.filter { $0.removedAt == nil }.sorted { $0.expiresAt < $1.expiresAt }
    }

    init(
        repository: any TrackingRepository,
        scheduler: any StashNotificationScheduling = StashNotificationScheduler()
    ) {
        self.repository = repository
        self.scheduler = scheduler
    }

    func refresh(now: Date = Date()) async {
        guard !isBusy else { return }
        revision += 1
        let revision = revision
        do {
            let export = try await repository.exportTrackingData(appVersion: nil, now: now)
            guard revision == self.revision else { return }
            let state = export.stash ?? StashState()
            let forecast = StashForecaster().forecast(
                state: state, regimens: export.regimens,
                events: export.injectionEvents, now: now)
            self.now = now
            self.state = state
            self.forecast = forecast
            self.warnings = hasStarted ? StashWarningPlanner().warnings(state: state, forecast: forecast) : []
            errorMessage = nil
            do {
                try await scheduler.replace(
                    warnings: warnings, enabled: state.preferences.notificationsEnabled, now: now)
                guard revision == self.revision else { return }
                notificationMessage =
                    permissionDenied
                    ? "Notifications are not allowed. Stash warnings remain visible in the app." : nil
            } catch {
                guard revision == self.revision else { return }
                notificationMessage =
                    "Stash reminders could not be refreshed. In-app warnings remain available."
            }
        } catch {
            guard revision == self.revision else { return }
            errorMessage = error.localizedDescription
            await scheduler.cancel()
        }
    }

    @discardableResult
    func add(_ draft: StashLotDraft) async -> Bool {
        do { return await add(try draft.makeLot(now: Date())) } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func add(_ lot: StashLot) async -> Bool {
        await mutate { try await self.repository.saveStashLot(lot) }
    }

    @discardableResult
    func remove(_ lot: StashLot) async -> Bool {
        await mutate { try await self.repository.removeStashLot(id: lot.id, at: Date()) }
    }

    @discardableResult
    func reset() async -> Bool {
        await mutate { try await self.repository.resetStash(at: Date()) }
    }

    @discardableResult
    func savePreferences(_ preferences: StashPreferences) async -> Bool {
        if preferences.notificationsEnabled && !state.preferences.notificationsEnabled {
            do {
                permissionDenied = try await !scheduler.requestAuthorization()
            } catch { notificationMessage = error.localizedDescription }
        }
        return await mutate { try await self.repository.saveStashPreferences(preferences) }
    }

    private func mutate(_ operation: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        revision += 1
        isBusy = true
        do {
            try await operation()
            isBusy = false
            await refresh()
            return true
        } catch {
            isBusy = false
            errorMessage = error.localizedDescription
            return false
        }
    }
}
