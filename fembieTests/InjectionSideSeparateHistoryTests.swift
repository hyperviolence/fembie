import Foundation
import Testing
@testable import fembie

@MainActor
struct InjectionSideSeparateHistoryTests {
    private let fixture = InjectionSideTestSupport.self

    @Test func separateActualHistoryParticipatesWithoutChangingScheduleOrPKInput() async throws {
        let value = try fixture.regimen()
        let repository = TestTrackingRepository(regimens: [value])
        let separate = fixture.event(in: value, day: 8.5, side: .left)
        try await repository.save(separate)
        let model = RegimenViewModel(repository: repository, clock: { InjectionSideTestSupport.now })
        await model.load()
        let pending = try #require(model.regimens.first?.injectionEvents.last)
        #expect(model.suggestedInjectionSide(for: pending) == .right)
        #expect(model.allEvents.contains { $0.id == separate.id })
        #expect(model.regimens.first?.injectionEvents.contains { $0.id == separate.id } == false)
        #expect(model.separateInjectionEvents.first?.isIndividual == false)
        #expect(model.separateInjectionEvents.first?.scheduledAt == separate.scheduledAt)
        try await model.addIndividualDose(regimenID: value.id, date: fixture.now, doseText: "2")
        #expect(model.regimens.first?.injectionEvents.first(where: { $0.isIndividual })?.injectionSide == .right)
    }

    @Test func nestedPrecedencePreventsDuplicateRowsAndAnchors() async throws {
        var value = try fixture.regimen()
        value.injectionEvents[8].adjustment = .confirmed
        value.injectionEvents[8].injectionSide = .right
        let repository = TestTrackingRepository(regimens: [value])
        var duplicate = value.injectionEvents[8]
        duplicate.injectionSide = .left
        try await repository.save(duplicate)
        let model = RegimenViewModel(repository: repository, clock: { InjectionSideTestSupport.now })
        await model.load()
        #expect(model.allEvents.filter { $0.id == duplicate.id }.count == 1)
        #expect(model.allEvents.first { $0.id == duplicate.id }?.injectionSide == .right)
        let pending = try #require(model.regimens.first?.injectionEvents.last)
        #expect(model.suggestedInjectionSide(for: pending) == .left)
    }

    @Test func separateCorrectionFailedWriteAndRouteGuardPreserveHistory() async throws {
        let value = try fixture.regimen()
        let repository = TestTrackingRepository(regimens: [value])
        let separate = fixture.event(in: value, day: 8.5, side: .left)
        try await repository.save(separate)
        let model = RegimenViewModel(repository: repository, clock: { InjectionSideTestSupport.now })
        await model.load()
        #expect(await model.setAdjustment(eventID: separate.id, to: .confirmed, injectionSide: .right))
        #expect(try await repository.injectionEvents().first?.injectionSide == .right)
        #expect(model.separateInjectionEvents.first?.id == separate.id)
        #expect(model.separateInjectionEvents.first?.scheduledAt == separate.scheduledAt)
        #expect(model.separateInjectionEvents.first?.isIndividual == false)
        await repository.configure(failWrites: true)
        #expect(await !model.setAdjustment(eventID: separate.id, to: .skipped, injectionSide: .left))
        #expect(model.separateInjectionEvents.first?.injectionSide == .right)
        #expect(model.separateInjectionEvents.first?.adjustment == .confirmed)
        model.beginEditing(value)
        model.selectedEster = .estradiolGel
        model.selectedRoute = .transdermal
        #expect(model.validationMessage?.contains("Create a new regimen") == true)
    }

    @Test func diskOwnerRouteChangeCannotInvalidateSeparateHistory() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-route-review-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        var value = try fixture.regimen(side: nil)
        try await repository.save(value)
        let separate = fixture.event(in: value, day: 8.5, side: .left)
        try await repository.save(separate)
        value.route = .transdermal
        await #expect(throws: (any Error).self) { try await repository.save(value) }
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.regimens().first?.route == .intramuscular)
        #expect(try await restarted.injectionEvents().first?.injectionSide == .left)
        try await restarted.syncSnapshot().validate()
    }

    @Test func selfBackupRetainsSeparateHistoryAndRecommendations() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-self-review-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = TestTrackingRepository(regimens: [try fixture.regimen()])
        let owner = try #require(try await repository.regimens().first)
        try await repository.save(fixture.event(in: owner, day: 8.5, side: .left))
        let backup = try await DataExporter(repository: repository).makeFile()
        let restored = FileTrackingRepository(baseURL: directory)
        try await DataImporter(repository: restored).importData(backup.data)
        let model = RegimenViewModel(repository: restored, clock: { InjectionSideTestSupport.now })
        await model.load()
        let pending = try #require(model.regimens.first?.injectionEvents.last)
        #expect(model.suggestedInjectionSide(for: pending) == .right)
        #expect(model.separateInjectionEvents.first?.isIndividual == false)
    }

    @Test func duplicateSideCorrectionsRemainConsistentInBothDirectionsAndBackup() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-duplicates-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        var value = try fixture.regimen()
        value.injectionEvents[0].injectionSide = .left
        try await repository.save(value)
        try await repository.save(value.injectionEvents[0])
        value.injectionEvents[0].injectionSide = .right
        try await repository.save(value)
        #expect(try await repository.injectionEvents().first?.injectionSide == .right)
        var event = value.injectionEvents[0]
        event.injectionSide = .left
        try await repository.save(event)
        #expect(try await repository.regimens().first?.injectionEvents[0].injectionSide == .left)
        let backup = try await DataExporter(repository: repository).makeFile()
        _ = try DataImportValidator().decodeAndValidate(backup.data)
    }

    @Test func duplicateWriteFailureRollsBackBothStoresAndCache() async throws {
        let directory = URL.temporaryDirectory.appending(path: "sides-duplicate-failure-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileTrackingRepository(baseURL: directory)
        var value = try fixture.regimen()
        value.injectionEvents[0].injectionSide = .left
        try await repository.save(value)
        try await repository.save(value.injectionEvents[0])
        let failing = FileTrackingRepository(baseURL: directory, replacementWriter: { data, url in
            if url.lastPathComponent == "injectionEvents.json" { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
        })
        value.injectionEvents[0].injectionSide = .right
        await #expect(throws: (any Error).self) { try await failing.save(value) }
        #expect(try await failing.regimens().first?.injectionEvents[0].injectionSide == .left)
        #expect(try await failing.injectionEvents().first?.injectionSide == .left)
        let restarted = FileTrackingRepository(baseURL: directory)
        #expect(try await restarted.regimens().first?.injectionEvents[0].injectionSide == .left)
        #expect(try await restarted.injectionEvents().first?.injectionSide == .left)
    }
}
