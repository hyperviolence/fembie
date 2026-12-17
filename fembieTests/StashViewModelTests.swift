import Foundation
import Testing

@testable import fembie

@MainActor
struct StashViewModelTests {
    private let fixture = StashTestSupport.self

    @Test func deniedPermissionKeepsWarningsAndNeverPromptsOnRefresh() async throws {
        let repository = TestTrackingRepository(regimens: [try fixture.regimen(start: 0)])
        try await repository.saveStashLot(fixture.lot(quantity: 0))
        let scheduler = TestStashNotificationScheduler()
        scheduler.authorization = false
        let model = StashViewModel(repository: repository, scheduler: scheduler)
        await model.refresh(now: fixture.date(0))
        #expect(!model.currentWarnings.isEmpty)
        #expect(scheduler.authorizationCalls == 0)
        var preferences = model.state.preferences
        preferences.notificationsEnabled = true
        #expect(await model.savePreferences(preferences))
        #expect(scheduler.authorizationCalls == 1)
        #expect(model.notificationMessage != nil)
        #expect(!model.currentWarnings.isEmpty)
    }

    @Test func notificationFailureDoesNotHideStockOrWarnings() async throws {
        let repository = TestTrackingRepository(regimens: [try fixture.regimen(start: 0)])
        try await repository.saveStashLot(fixture.lot(quantity: 0))
        let scheduler = TestStashNotificationScheduler()
        scheduler.fail = true
        let model = StashViewModel(repository: repository, scheduler: scheduler)
        await model.refresh(now: fixture.date(0))
        #expect(model.state.lots.count == 1)
        #expect(!model.warnings.isEmpty)
        #expect(model.notificationMessage != nil)
        #expect(model.errorMessage == nil)
    }

    @Test func failedWriteRetainsStateAndCommittedMutationsRefresh() async throws {
        let repository = TestTrackingRepository()
        let scheduler = TestStashNotificationScheduler()
        let model = StashViewModel(repository: repository, scheduler: scheduler)
        await repository.configure(failWrites: true)
        #expect(await !model.add(fixture.lot()))
        #expect(model.state.lots.isEmpty)
        await repository.configure()
        let lot = fixture.lot()
        #expect(await model.add(lot))
        #expect(model.visibleLots.count == 1)
        #expect(await model.remove(lot))
        #expect(model.visibleLots.isEmpty)
        #expect(await model.reset())
        #expect(model.state.lots.isEmpty)
    }

    @Test func invalidDraftNeverWritesAndReadFailureCancelsQueue() async throws {
        let repository = TestTrackingRepository()
        let scheduler = TestStashNotificationScheduler()
        let model = StashViewModel(repository: repository, scheduler: scheduler)
        #expect(await !model.add(StashLotDraft()))
        #expect(try await repository.stashState().lots.isEmpty)
        await repository.configure(failReads: true)
        await model.refresh()
        #expect(model.errorMessage != nil)
        #expect(scheduler.cancellations == 1)
    }
}
