import Foundation
import Testing
@testable import fembie

struct InjectionSideRotationTests {
    private let fixture = InjectionSideTestSupport.self

    @Test(arguments: InjectionSide.allCases)
    func firstChoiceAndIndependentHistories(side: InjectionSide) throws {
        var first = try fixture.regimen(side: side)
        let second = try fixture.regimen(side: side)
        #expect(InjectionSideRotation.nextSide(in: first, now: fixture.now) == side)
        first.injectionEvents.append(fixture.event(in: first, day: 1, side: side))
        #expect(InjectionSideRotation.nextSide(in: first, now: fixture.now) == side.opposite)
        #expect(InjectionSideRotation.nextSide(in: second, now: fixture.now) == side)
    }

    @Test func onlyKnownPastActualAdministrationsAnchorRotation() throws {
        var value = try fixture.regimen()
        value.injectionEvents = [
            fixture.event(in: value, day: 1, side: .left),
            fixture.event(in: value, day: 2, side: .right, adjustment: .none),
            fixture.event(in: value, day: 3, side: .right, adjustment: .skipped),
            fixture.event(in: value, day: 4, side: nil),
            fixture.event(in: value, day: 11, side: .right),
            fixture.event(in: value, day: 5, side: .right,
                          adjustment: .moved(actualAt: fixture.now.addingTimeInterval(1)))
        ]
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == .right)
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now,
                                             through: fixture.now.addingTimeInterval(99_999)) == .right)
    }

    @Test func movedActualTimeAndBackdatedCutoffDetermineChronology() throws {
        var value = try fixture.regimen(side: .right)
        let moved = fixture.event(in: value, day: 1, side: .left,
                                  adjustment: .moved(actualAt: fixture.start.addingTimeInterval(8 * 86_400)))
        let other = fixture.event(in: value, day: 6, side: .right, individual: true)
        value.injectionEvents = [other, moved]
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == .right)
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now,
                                             through: fixture.start.addingTimeInterval(7 * 86_400)) == .left)
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now, excluding: moved.id) == .left)
        value.injectionEvents.reverse()
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == .right)
    }

    @Test func tieBreakingIsDeterministicAcrossArrayOrdering() throws {
        var value = try fixture.regimen()
        let first = fixture.event(in: value, day: 1, side: .left)
        let second = fixture.event(in: value, day: 1, side: .right)
        value.injectionEvents = [first, second]
        let expected = InjectionSideRotation.nextSide(in: value, now: fixture.now)
        value.injectionEvents.reverse()
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == expected)
    }

    @Test func disabledTrackingRetainsHistoryWithoutSuggestions() throws {
        var value = try fixture.regimen(side: nil)
        value.injectionEvents = [fixture.event(in: value, day: 1, side: .left)]
        try value.validate()
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == nil)
        value.firstInjectionSide = .right
        #expect(InjectionSideRotation.nextSide(in: value, now: fixture.now) == .right)
    }

    @Test func scheduleRepairAndExtensionPreserveSideAndIdentity() throws {
        var value = try fixture.regimen()
        let original = try #require(value.injectionEvents.first)
        value.injectionEvents[0] = InjectionEvent(id: original.id, regimenID: value.id,
            scheduledAt: original.scheduledAt.addingTimeInterval(120), doseMilligramsOfEster: 4,
            adjustment: .confirmed, injectionSide: .right)
        let repaired = try #require(RegimenScheduleRepair.restoringScheduledDates(in: value))
        #expect(repaired.injectionEvents.first?.id == original.id)
        #expect(repaired.injectionEvents.first?.injectionSide == .right)
        let actualAt = original.scheduledAt.addingTimeInterval(120)
        #expect(repaired.injectionEvents.first?.adjustment == .moved(actualAt: actualAt))
        let extended = try InjectionSchedule().extending(repaired, through: fixture.now.addingTimeInterval(30 * 86_400))
        #expect(extended.injectionEvents.first?.injectionSide == .right)
        #expect(extended.injectionEvents.first?.scheduledAt == original.scheduledAt)
    }

    @Test func legacyMetadataDefaultsOffAndInvalidEnumFails() throws {
        let original = try fixture.regimen(side: nil)
        let encoder = JSONEncoder()
        let data = try encoder.encode(original)
        let restored = try JSONDecoder().decode(Regimen.self, from: data)
        #expect(restored.firstInjectionSide == nil)
        #expect(restored.injectionEvents.allSatisfy { $0.injectionSide == nil })
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["firstInjectionSide"] = "middle"
        let invalid = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Regimen.self, from: invalid) }
        let eventData = try encoder.encode(original.injectionEvents[0])
        var event = try #require(JSONSerialization.jsonObject(with: eventData) as? [String: Any])
        event["injectionSide"] = "middle"
        let invalidEvent = try JSONSerialization.data(withJSONObject: event)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(InjectionEvent.self, from: invalidEvent) }
    }

    @Test(arguments: [EstradiolRoute.transdermal, .oral])
    func ineligibleRoutesRejectSettingsAndRecordedHistory(route: EstradiolRoute) throws {
        var value = try fixture.regimen()
        value.route = route
        #expect(throws: (any Error).self) { try value.validate() }
        value.firstInjectionSide = nil
        value.injectionEvents[0].injectionSide = .left
        #expect(throws: (any Error).self) { try value.validate() }
    }
}
