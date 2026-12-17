import Foundation

/// An asynchronous storage boundary that can be implemented by an actor.
nonisolated protocol TrackingRepository: Sendable {
    func exportTrackingData(appVersion: String?, now: Date) async throws -> DataExport
    func stashState() async throws -> StashState
    func reconcileStash(now: Date) async throws -> StashState
    func saveStashLot(_ lot: StashLot) async throws
    func removeStashLot(id: UUID, at date: Date) async throws
    func resetStash(at date: Date) async throws
    func saveStashPreferences(_ preferences: StashPreferences) async throws
    func replaceTrackingData(regimens: [Regimen], injectionEvents: [InjectionEvent], checkIns: [CheckIn],
                             stash: StashState?, at date: Date) async throws
    func regimens() async throws -> [Regimen]
    func injectionEvents() async throws -> [InjectionEvent]
    func checkIns() async throws -> [CheckIn]
    func labResults() async throws -> [LabResult]
    /// Inserts or updates one regimen, including its injection events.
    func save(_ regimen: Regimen) async throws
    func save(_ event: InjectionEvent) async throws
    func save(_ checkIn: CheckIn) async throws
    func save(_ result: LabResult) async throws
    func deleteRegimen(id: UUID) async throws
    func replaceTrackingData(regimens: [Regimen], injectionEvents: [InjectionEvent], checkIns: [CheckIn]) async throws
    func resetRegimenData() async throws
    func resetWellbeingData() async throws
    func deleteLabResult(id: UUID) async throws
    func deleteCustomMetric(id: UUID) async throws
}
