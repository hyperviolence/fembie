import Foundation
import Observation

@MainActor
@Observable
final class RegimenNotificationViewModel {
    var preferences: RegimenNotificationPreferences {
        didSet {
            message = nil
            if let data = try? JSONEncoder().encode(preferences) { settings.set(data, forKey: Self.settingsKey) }
        }
    }
    private(set) var message: String?
    private(set) var scheduledCount = 0
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let scheduler: any RegimenNotificationScheduling
    @ObservationIgnored private var revision = 0
    private static let settingsKey = "regimenNotificationPreferences"

    init(settings: UserDefaults = .standard,
         scheduler: any RegimenNotificationScheduling = RegimenNotificationScheduler()) {
        self.settings = settings
        self.scheduler = scheduler
        if let data = settings.data(forKey: Self.settingsKey),
           let saved = try? JSONDecoder().decode(RegimenNotificationPreferences.self, from: data) {
            preferences = saved
        } else {
            preferences = RegimenNotificationPreferences()
        }
    }

    func refresh(regimen: Regimen?, now: Date = Date()) async {
        await refresh(regimens: regimen.map { [$0] } ?? [], now: now)
    }

    func refresh(regimens: [Regimen], now: Date = Date()) async {
        revision += 1
        let requestRevision = revision
        let selected = preferences
        func isCurrent() -> Bool {
            revision == requestRevision && preferences == selected && !Task.isCancelled
        }
        do {
            guard selected.enabled else {
                _ = try await scheduler.replace(events: [])
                if isCurrent() { scheduledCount = 0 }
                return
            }
            message = nil
            let allowed = try await scheduler.authorize()
            guard isCurrent() else { return }
            guard allowed else {
                preferences.enabled = false
                message =
                    """
                    Notifications are disabled in iOS. Allow notifications for fembie in Settings, then turn \
                    this on again.
                    """
                _ = try await scheduler.replace(events: [])
                scheduledCount = 0
                return
            }
            var identifiers: Set<String> = []
            let events = try regimens.flatMap {
                try RegimenReminderCalculator().events(regimen: $0, leadTime: selected.leadTime, now: now)
            }.sorted {
                if $0.timestamp == $1.timestamp { return $0.id < $1.id }
                return $0.timestamp < $1.timestamp
            }.filter { identifiers.insert($0.id).inserted }
            guard isCurrent() else { return }
            let count = try await scheduler.replace(events: events)
            guard isCurrent() else { return }
            scheduledCount = count
            updateMessage(hasRegimens: !regimens.isEmpty, eventCount: events.count, scheduled: count)
        } catch {
            guard isCurrent() else { return }
            _ = try? await scheduler.replace(events: [])
            guard isCurrent() else { return }
            scheduledCount = 0
            message = "Could not schedule dose reminders: \(error.localizedDescription)"
        }
    }
    private func updateMessage(hasRegimens: Bool, eventCount: Int, scheduled: Int) {
        if !hasRegimens {
            message = "Save a regimen to schedule dose reminders."
        } else if eventCount == 0 {
            message = "No upcoming reminders in the next 90 days. The selected advance time may already have passed."
        } else if scheduled < eventCount {
            message = "The nearest \(scheduled) reminders are scheduled. Open fembie regularly to schedule later doses."
        }
    }

}
