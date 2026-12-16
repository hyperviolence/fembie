import Foundation

@testable import fembie

@MainActor
final class TestStashNotificationScheduler: StashNotificationScheduling {
    var authorization = true
    var authorizationCalls = 0
    var replacementCalls = 0
    var cancellations = 0
    var fail = false
    var warnings: [StashWarning] = []
    var enabled = false

    func requestAuthorization() async throws -> Bool {
        authorizationCalls += 1
        return authorization
    }

    func replace(warnings: [StashWarning], enabled: Bool, now: Date) async throws {
        replacementCalls += 1
        if fail { throw CocoaError(.fileWriteUnknown) }
        self.warnings = warnings
        self.enabled = enabled
    }

    func cancel() async { cancellations += 1 }
}
