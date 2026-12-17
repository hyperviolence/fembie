import Foundation
import Testing

@testable import fembie

struct StashNotificationContinuationTests {
  @Test func recoveredWindowRearmsDespiteHistoricalDeficitAndContinuousShortageDoesNot() throws {
    let fixture = StashTestSupport.self
    var past = fixture.intake(day: 1, milligrams: 5)
    let alias = UUID()
    past.id = "individual/\(alias)"
    past.eventAliases = [alias]
    let lot = fixture.lot(opened: 2)
    let state = StashState(lots: [lot], intakes: [past])
    let allocation = StashAllocator().allocate(lots: state.lots, intakes: state.intakes)
    #expect(allocation.deficits[past.id] == 5)
    var forecast = StashForecastResult(current: allocation, evaluatedAt: fixture.date(3))
    forecast.firstUncoveredByProduct[fixture.product] = fixture.date(30)
    let recovered = try #require(StashWarningPlanner().warnings(state: state, forecast: forecast).first)
    #expect(recovered.rearmsDeliveredEpisode)
    let plan = StashNotificationPlanner().plan(
      warnings: [recovered], pending: [], remembered: [recovered.id: fixture.date(1)], now: fixture.date(3))
    #expect(plan.desired.count == 1)
    forecast.current.remaining[lot.id] = 0
    let continuous = try #require(StashWarningPlanner().warnings(state: state, forecast: forecast).first)
    #expect(!continuous.rearmsDeliveredEpisode)
    #expect(StashNotificationPlanner().plan(
      warnings: [continuous], pending: [], remembered: [continuous.id: fixture.date(1)], now: fixture.date(3)
    ).desired.isEmpty)
  }

  @Test func deliveredWarningCanRearmWhenScheduleRecoversBeyondLead() throws {
    let fixture = StashTestSupport.self
    let state = StashState(lots: [fixture.lot()])
    var firstForecast = StashForecastResult(
      current: StashAllocator().allocate(lots: state.lots, intakes: []),
      evaluatedAt: fixture.date(0))
    firstForecast.firstUncoveredByProduct[fixture.product] = fixture.date(3)
    var laterForecast = firstForecast
    laterForecast.evaluatedAt = fixture.date(1)
    laterForecast.firstUncoveredByProduct[fixture.product] = fixture.date(30)
    let first = try #require(
      StashWarningPlanner().warnings(state: state, forecast: firstForecast).first)
    let recovered = try #require(
      StashWarningPlanner().warnings(state: state, forecast: laterForecast).first)
    #expect(recovered.notifyAt > fixture.date(1))
    let plan = StashNotificationPlanner().plan(
      warnings: [recovered], pending: [], remembered: [first.id: fixture.date(0)],
      now: fixture.date(1))
    #expect(plan.desired.count == 1)
  }
}
