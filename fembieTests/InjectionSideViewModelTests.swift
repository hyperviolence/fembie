import Foundation
import Testing
@testable import fembie

@MainActor
struct InjectionSideViewModelTests {
    private let fixture = InjectionSideTestSupport.self

    private func model(_ regimen: Regimen, repository: TestTrackingRepository? = nil) async -> RegimenViewModel {
        let model = RegimenViewModel(repository: repository ?? TestTrackingRepository(regimens: [regimen]),
                                    clock: { InjectionSideTestSupport.now })
        await model.load()
        return model
    }

    @Test func recordingScheduledTimeReplacesMovedAndSkippedStatus() async throws {
        var value = try fixture.regimen()
        let scheduled = value.injectionEvents[1].scheduledAt
        value.injectionEvents[1].adjustment = .moved(actualAt: scheduled.addingTimeInterval(3600))
        let model = await model(value)
        let id = value.injectionEvents[1].id
        #expect(await model.setAdjustment(eventID: id, to: .confirmed, injectionSide: .right,
                                          preserveConfirmationTime: false))
        #expect(model.regimens.first?.injectionEvents[1].adjustment == .confirmed)
        #expect(model.regimens.first?.injectionEvents[1].injectionSide == .right)
        #expect(await model.setAdjustment(eventID: id, to: .skipped))
        #expect(await model.setAdjustment(eventID: id, to: .confirmed, injectionSide: .left,
                                          preserveConfirmationTime: false))
        #expect(model.regimens.first?.injectionEvents[1].adjustment == .confirmed)
        #expect(model.regimens.first?.injectionEvents[1].injectionSide == .left)
    }

    @Test func recordingActualTimePreservesChosenInstant() async throws {
        let value = try fixture.regimen()
        let model = await model(value)
        let event = value.injectionEvents[1]
        let actual = fixture.now.addingTimeInterval(-120)
        #expect(await model.setAdjustment(eventID: event.id, to: .moved(actualAt: actual),
                                          injectionSide: .left, preserveConfirmationTime: false))
        #expect(model.regimens.first?.injectionEvents[1].adjustment == .moved(actualAt: actual))
    }

    @Test func suggestedSideUsesChosenActualTime() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[3].adjustment = .confirmed
        value.injectionEvents[3].injectionSide = .left
        value.injectionEvents[7].adjustment = .confirmed
        value.injectionEvents[7].injectionSide = .right
        let model = await model(value)
        var event = value.injectionEvents[9]
        event.adjustment = .moved(actualAt: fixture.start.addingTimeInterval(5 * 86_400))
        #expect(model.suggestedInjectionSide(for: event) == .right)
        event.adjustment = .moved(actualAt: fixture.start.addingTimeInterval(9 * 86_400))
        #expect(model.suggestedInjectionSide(for: event) == .left)
    }

    @Test func earlyOutOfOrderTakenUsesActualHistoryNotPendingSlots() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[0].adjustment = .confirmed
        value.injectionEvents[0].injectionSide = .left
        let model = await model(value)
        let event = try #require(model.regimens.first?.injectionEvents.last)
        #expect(model.suggestedInjectionSide(for: event) == .right)
        #expect(await model.setAdjustment(eventID: event.id, to: .confirmed))
        let recorded = try #require(model.regimens.first?.injectionEvents.last)
        #expect(recorded.injectionSide == .right)
        #expect(recorded.adjustment == .moved(actualAt: fixture.now))
        #expect(recorded.id == event.id)
        #expect(recorded.scheduledAt == event.scheduledAt)
        #expect(recorded.doseMilligramsOfEster == event.doseMilligramsOfEster)
    }

    @Test func skippedAndAssumedDosesDoNotConsumeRotation() async throws {
        let value = try fixture.regimen(side: .right)
        let model = await model(value)
        let events = try #require(model.regimens.first?.injectionEvents)
        await model.setAdjustment(eventID: events[1].id, to: .skipped)
        await model.setAdjustment(eventID: events[3].id, to: .confirmed)
        #expect(model.regimens.first?.injectionEvents[3].injectionSide == .right)
        #expect(model.regimens.first?.injectionEvents[0].injectionSide == nil)
        #expect(model.regimens.first?.injectionEvents[1].injectionSide == nil)
    }

    @Test func backdatedRecordUsesOnlyEarlierActualHistory() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[1].adjustment = .confirmed
        value.injectionEvents[1].injectionSide = .left
        value.injectionEvents[8].adjustment = .confirmed
        value.injectionEvents[8].injectionSide = .right
        let model = await model(value)
        let target = try #require(model.regimens.first?.injectionEvents[4])
        #expect(model.suggestedInjectionSide(for: target) == .right)
        await model.setAdjustment(eventID: target.id, to: .confirmed)
        #expect(model.regimens.first?.injectionEvents[4].injectionSide == .right)
        let future = try #require(model.regimens.first?.injectionEvents[11])
        #expect(model.suggestedInjectionSide(for: future) == .left)
    }

    @Test func individualDosesAndManualCorrectionsUseOwnRegimenHistory() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[1].adjustment = .confirmed
        value.injectionEvents[1].injectionSide = .left
        let repository = TestTrackingRepository(regimens: [value, try fixture.regimen(side: .right)])
        let model = await model(value, repository: repository)
        try await model.addIndividualDose(regimenID: value.id,
                                          date: fixture.start.addingTimeInterval(3.5 * 86_400), doseText: "2")
        let linkedEvents = try #require(model.regimens.first { $0.id == value.id }?.injectionEvents)
        let linked = try #require(linkedEvents.first(where: { $0.isIndividual }))
        #expect(linked.injectionSide == .right)
        #expect(model.canRecordInjectionSide(for: linked))
        await model.setAdjustment(eventID: linked.id, to: linked.adjustment, injectionSide: .left)
        let changed = try #require(model.regimens.first { $0.id == value.id })
        #expect(InjectionSideRotation.nextSide(in: changed, now: fixture.now) == .right)
        #expect(changed.injectionEvents.first(where: { $0.isIndividual })?.doseMilligramsOfEster == 2)
        let other = try #require(model.regimens.first { $0.id != value.id })
        #expect(InjectionSideRotation.nextSide(in: other, now: fixture.now) == .right)
    }

    @Test func olderCorrectionDoesNotOverrideLatestActualAnchor() async throws {
        var value = try fixture.regimen()
        for index in [1, 8] {
            value.injectionEvents[index].adjustment = .confirmed
            value.injectionEvents[index].injectionSide = .left
        }
        let model = await model(value)
        await model.setAdjustment(eventID: value.injectionEvents[1].id, to: .confirmed, injectionSide: .right)
        let saved = try #require(model.regimens.first)
        #expect(InjectionSideRotation.nextSide(in: saved, now: fixture.now) == .right)
    }

    @Test func failedWriteLeavesStatusAndSideUnchanged() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[1].adjustment = .confirmed
        value.injectionEvents[1].injectionSide = .left
        let repository = TestTrackingRepository(regimens: [value])
        let model = await model(value, repository: repository)
        await repository.configure(failWrites: true)
        #expect(await !model.setAdjustment(eventID: value.injectionEvents[1].id, to: .confirmed, injectionSide: .right))
        #expect(model.regimens.first?.injectionEvents[1].injectionSide == .left)
        #expect(await !model.setAdjustment(eventID: value.injectionEvents[2].id, to: .confirmed, injectionSide: .right))
        #expect(model.regimens.first?.injectionEvents[2].adjustment == InjectionAdjustment.none)
        #expect(model.regimens.first?.injectionEvents[2].injectionSide == nil)
    }

    @Test func formReloadDisableEnableAndSafeEditsPreserveHistory() async throws {
        var value = try fixture.regimen(side: .right)
        value.injectionEvents[1].adjustment = .confirmed
        value.injectionEvents[1].injectionSide = .right
        let model = await model(value)
        model.beginEditing(value)
        #expect(model.tracksInjectionSides)
        #expect(model.firstInjectionSide == .right)
        model.tracksInjectionSides = false
        model.dose = "5"
        #expect(await model.saveRegimen())
        let saved = try #require(model.regimens.first)
        #expect(saved.firstInjectionSide == nil)
        #expect(saved.injectionEvents[1].injectionSide == .right)
        #expect(saved.injectionEvents[1].id == value.injectionEvents[1].id)
        model.beginEditing(saved)
        model.tracksInjectionSides = true
        model.firstInjectionSide = .left
        #expect(await model.saveRegimen())
        #expect(InjectionSideRotation.nextSide(in: try #require(model.regimens.first), now: fixture.now) == .left)
        model.beginAddingRegimen()
        #expect(!model.tracksInjectionSides)
    }

    @Test(arguments: ["start", "interval", "end", "route"])
    func incompatibleEditsCannotEraseKnownSideHistory(change: String) async throws {
        var value = try fixture.regimen()
        value.injectionEvents[2].adjustment = .confirmed
        value.injectionEvents[2].injectionSide = .left
        let model = await model(value)
        model.beginEditing(value)
        switch change {
        case "start": model.firstInjection = fixture.start.addingTimeInterval(1)
        case "interval": model.interval = "2"
        case "end":
            model.hasEffectiveUntil = true
            model.effectiveUntil = fixture.start.addingTimeInterval(86_400)
        default:
            model.selectedEster = .estradiolGel
            model.selectedRoute = .transdermal
        }
        #expect(model.validationMessage?.contains("Create a new regimen") == true)
        #expect(await !model.saveRegimen())
        #expect(model.regimens.first?.injectionEvents[2].injectionSide == .left)
    }

    @Test func standaloneSideIsIndependentAndIneligibleRoutesRejectIt() async throws {
        let model = await model(try fixture.regimen())
        try await model.addStandaloneDose(ester: .estradiolEnanthate, route: .intramuscular,
                                         date: fixture.now, doseText: "3", color: nil, injectionSide: .right)
        let standalone = try #require(model.regimens.first(where: { !$0.isRecurring }))
        #expect(standalone.injectionEvents.first?.injectionSide == .right)
        #expect(standalone.firstInjectionSide == .right)
        await #expect(throws: (any Error).self) {
            try await model.addStandaloneDose(ester: .estradiolGel, route: .transdermal,
                                             date: fixture.now, doseText: "3", color: nil, injectionSide: .right)
        }
    }
}
