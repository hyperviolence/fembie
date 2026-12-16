import Foundation

@MainActor
protocol StashNotificationScheduling {
    func requestAuthorization() async throws -> Bool
    func replace(warnings: [StashWarning], enabled: Bool, now: Date) async throws
    func cancel() async
}
