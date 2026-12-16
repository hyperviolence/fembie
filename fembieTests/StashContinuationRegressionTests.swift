import Foundation
import Synchronization
import Testing

@testable import fembie

struct StashContinuationRegressionTests {
  let fixture = StashTestSupport.self
  private func snapshot(_ regimen: Regimen, _ state: StashState) throws -> SyncSnapshot {
    var result = SyncSnapshot()
    try result.insert(regimen, key: "regimen/\(regimen.id)")
    try result.insertStash(state)
    return result
  }
  @Test func offlineFutureSkipSurvivesUnrelatedEdit() throws {
    var regimen = try fixture.regimen(start: 0)
    regimen.injectionEvents = [fixture.event(regimen, day: 1)]
    let ledger = StashLedger()
    let initial = try ledger.reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(0))
    var skip = regimen
    skip.injectionEvents[0].adjustment = .skipped
    let skipState = try ledger.reconciling(
      initial, regimens: [skip], events: [], now: fixture.date(0.5))
    var edit = regimen
    edit.doseMilligramsOfEster = 10
    let editState = try ledger.reconciling(
      initial, regimens: [edit], events: [], now: fixture.date(0.5))
    let merged = try SyncSnapshot.merge(
      local: snapshot(skip, skipState), remote: snapshot(edit, editState),
      baseline: snapshot(regimen, initial))
    let regs = try merged.values(Regimen.self, prefix: "regimen/")
    #expect(regs[0].injectionEvents[0].adjustment == .skipped)
    let final = try ledger.reconciling(
      try #require(try merged.stashState()), regimens: regs, events: [], now: fixture.date(1.5))
    #expect(final.intakes.filter(\.isActive).isEmpty)
  }
  @Test func offlineEarlyTakenSurvivesAutomaticAssumption() throws {
    var regimen = try fixture.regimen(start: 0)
    regimen.injectionEvents = [fixture.event(regimen, day: 1)]
    let ledger = StashLedger()
    let initial = try ledger.reconciling(
      StashState(lots: [fixture.lot(expiry: 0.75)]), regimens: [regimen], events: [],
      now: fixture.date(0))
    var taken = regimen
    taken.injectionEvents[0].adjustment = .moved(actualAt: fixture.date(0.5))
    let manual = try ledger.reconciling(
      initial, regimens: [taken], events: [], now: fixture.date(0.5))
    let assumed = try ledger.reconciling(
      initial, regimens: [regimen], events: [], now: fixture.date(1.5))
    let merged = try SyncSnapshot.merge(
      local: snapshot(taken, manual), remote: snapshot(regimen, assumed),
      baseline: snapshot(regimen, initial))
    let regs = try merged.values(Regimen.self, prefix: "regimen/")
    let state = try #require(try merged.stashState())
    #expect(regs[0].injectionEvents[0].adjustment == .moved(actualAt: fixture.date(0.5)))
    #expect(state.intakes[0].administeredAt == fixture.date(0.5))
    #expect(StashAllocator().allocate(lots: state.lots, intakes: state.intakes).deficits.isEmpty)
  }
  @Test func offlineDoseEditCannotDoubleDebitOneOccurrence() throws {
    let regimen = try fixture.regimen(start: 0)
    let ledger = StashLedger()
    let initial = try ledger.reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(0))
    var edit = regimen
    edit.doseMilligramsOfEster = 10
    let edited = try ledger.reconciling(
      initial, regimens: [edit], events: [], now: fixture.date(0.5))
    let assumed = try ledger.reconciling(
      initial, regimens: [regimen], events: [], now: fixture.date(1.5))
    let merged = try SyncSnapshot.merge(
      local: snapshot(edit, edited), remote: snapshot(regimen, assumed),
      baseline: snapshot(regimen, initial))
    let regs = try merged.values(Regimen.self, prefix: "regimen/")
    let state = try ledger.reconciling(
      try #require(try merged.stashState()), regimens: regs, events: [], now: fixture.date(1.5))
    #expect(state.intakes.filter { $0.scheduledAt == fixture.date(1) && $0.isActive }.count == 1)
    #expect(
      state.intakes.first { $0.scheduledAt == fixture.date(1) && $0.isActive }?.milligrams == 10)
  }
  @Test func fractionalEarlierLotCombinesWithLaterWholeUnit() throws {
    let product = StashProduct(
      form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
    var first = fixture.lot(
      quantity: 1, expiry: 10, concentration: 100, product: product, unit: .units)
    first.permitsFractionalUnits = true
    let second = fixture.lot(
      quantity: 1, expiry: 20, concentration: 300, product: product, unit: .units)
    let intake = fixture.intake(day: 1, milligrams: 350, product: product)
    let result = StashAllocator().allocate(lots: [first, second], intakes: [intake])
    #expect(result.deficits.isEmpty)
    #expect(result.remaining[first.id] == 0.5)
    #expect(result.remaining[second.id] == 0)
  }
  @Test func resetThenBackwardClockStillConsumesNextManualIntake() async throws {
    let url = URL.temporaryDirectory.appending(path: "reviewResetClock-\(UUID())")
    defer { try? FileManager.default.removeItem(at: url) }
    let clock = Mutex(StashTestSupport.date(0))
    let repo = FileTrackingRepository(baseURL: url, clock: { clock.withLock { $0 } })
    var regimen = try fixture.regimen(start: 0)
    regimen.injectionEvents = [fixture.event(regimen, day: 1.5)]
    try await repo.save(regimen)
    try await repo.saveStashLot(fixture.lot())
    clock.withLock { $0 = fixture.date(2) }
    try await repo.resetStash(at: fixture.date(2))
    clock.withLock { $0 = fixture.date(1) }
    try await repo.saveStashLot(fixture.lot(opened: 1))
    clock.withLock { $0 = fixture.date(1.5) }
    regimen.injectionEvents[0].adjustment = .confirmed
    try await repo.save(regimen)
    let state = try await repo.stashState()
    #expect(state.intakes.contains { $0.scheduledAt == fixture.date(1.5) && $0.isActive })
  }
  @Test func validPostResetStateCannotLoseUsageDuringSyncRoundtrip() throws {
    var lot = fixture.lot(opened: 1)
    lot.resetBoundary = fixture.date(2)
    var intake = fixture.intake(day: 1.5, milligrams: 5)
    let alias = UUID()
    intake.id = "individual/\(alias)"
    intake.eventAliases = [alias]
    let state = StashState(
      lots: [lot], intakes: [intake], reconciliationFloor: fixture.date(2), resetAt: fixture.date(2)
    )
    try state.validate()
    var snapshot = SyncSnapshot()
    try snapshot.insertStash(state)
    #expect(try snapshot.stashState() == state)
  }
  @Test func alternateOrdinalSpellingCannotDuplicateLogicalUsage() throws {
    let regimen = try fixture.regimen(start: 0)
    var state = try StashLedger().reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(1))
    var duplicate = try #require(state.intakes.first)
    duplicate.id = String(duplicate.id.split(separator: "/")[0]) + "/1"
    duplicate.eventAliases = [UUID()]
    state.intakes.append(duplicate)
    #expect(throws: StashError.self) { try state.validate() }
  }
  @Test func backwardClockABAEditsDoNotReuseGenerationID() throws {
    var regimen = try fixture.regimen(start: 0)
    let ledger = StashLedger()
    var state = try ledger.reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(0))
    regimen.doseMilligramsOfEster = 10
    state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(2))
    regimen.doseMilligramsOfEster = 5
    state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(1))
    regimen.doseMilligramsOfEster = 15
    state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(1.5))
    regimen.doseMilligramsOfEster = 5
    state = try ledger.reconciling(state, regimens: [regimen], events: [], now: fixture.date(1.7))
    #expect(Set(state.bindings.map(\.id)).count == state.bindings.count)
  }
  @Test func baselineSettledQuantitySurvivesOfflineRevisionWinner() throws {
    let regimen = try fixture.regimen(start: 0)
    let ledger = StashLedger()
    let baselineState = try ledger.reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(1))
    var edit = regimen
    edit.doseMilligramsOfEster = 10
    let edited = try ledger.reconciling(
      baselineState, regimens: [edit], events: [], now: fixture.date(1.5))
    let refresh = try ledger.reconciling(
      baselineState, regimens: [regimen], events: [], now: fixture.date(1.5))
    let merged = try SyncSnapshot.merge(
      local: snapshot(edit, edited), remote: snapshot(regimen, refresh),
      baseline: snapshot(regimen, baselineState))
    let state = try ledger.reconciling(
      try #require(try merged.stashState()),
      regimens: merged.values(Regimen.self, prefix: "regimen/"), events: [], now: fixture.date(2.5))
    #expect(
      state.intakes.filter { $0.scheduledAt == fixture.date(1) && $0.isActive }.map(\.milligrams)
        == [5])
    #expect(
      state.intakes.filter { $0.scheduledAt == fixture.date(2) && $0.isActive }.map(\.milligrams)
        == [10])
  }
  @Test func separateIndividualAdministrationsAtSameTimeRemainSeparate() throws {
    var regimen = try fixture.regimen(start: 0)
    regimen.individualDoseOnly = true
    let ledger = StashLedger()
    let initial = try ledger.reconciling(
      StashState(lots: [fixture.lot()]), regimens: [regimen], events: [], now: fixture.date(0))
    let first = fixture.event(regimen, day: 1, adjustment: .confirmed, individual: true)
    let second = fixture.event(regimen, day: 1, adjustment: .confirmed, individual: true)
    let one = try ledger.reconciling(
      initial, regimens: [regimen], events: [first], now: fixture.date(1))
    let two = try ledger.reconciling(
      initial, regimens: [regimen], events: [second], now: fixture.date(1))
    var local = try snapshot(regimen, one)
    try local.insert(first, key: "event/\(first.id)")
    var remote = try snapshot(regimen, two)
    try remote.insert(second, key: "event/\(second.id)")
    let merged = try SyncSnapshot.merge(
      local: local, remote: remote, baseline: snapshot(regimen, initial))
    let state = try ledger.reconciling(
      try #require(try merged.stashState()),
      regimens: merged.values(Regimen.self, prefix: "regimen/"),
      events: merged.values(InjectionEvent.self, prefix: "event/"), now: fixture.date(1.5))
    #expect(state.intakes.filter(\.isActive).count == 2)
    #expect(
      StashAllocator().allocate(lots: state.lots, intakes: state.intakes).remaining.values.first
        == 9)
  }
}
