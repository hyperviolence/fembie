import Foundation

/// One settled intake. Amount and medication remain independent of subsequent regimen edits.
nonisolated struct StashIntake: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var regimenID: UUID
    var eventAliases: Set<UUID>
    var scheduledAt: Date
    var administeredAt: Date
    var product: StashProduct
    var milligrams: Double
    /// A persisted zero correction, rather than deleting the identity, supports offline convergence.
    var isActive: Bool
    var lastAdjustment: InjectionAdjustment = .none
    /// Logical reset provenance is independent of administration wall-clock time.
    var resetBoundary: Date?
    /// A winning schedule revision retired this automatic assumption; stale copies cannot revive it.
    var supersededByGenerationID: String?
    /// Nil legacy provenance conservatively retains its frozen quantity.
    var settledQuantity: Bool?
    var hasSettledQuantity: Bool { settledQuantity ?? true }

    private enum CodingKeys: String, CodingKey {
        case id, regimenID, eventAliases, scheduledAt, administeredAt, product, milligrams, isActive,
            lastAdjustment, resetBoundary, supersededByGenerationID, settledQuantity
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(regimenID, forKey: .regimenID)
        try values.encode(eventAliases.sorted { $0.uuidString < $1.uuidString }, forKey: .eventAliases)
        try values.encode(scheduledAt, forKey: .scheduledAt)
        try values.encode(administeredAt, forKey: .administeredAt)
        try values.encode(product, forKey: .product)
        try values.encode(milligrams, forKey: .milligrams)
        try values.encode(isActive, forKey: .isActive)
        try values.encode(lastAdjustment, forKey: .lastAdjustment)
        try values.encodeIfPresent(resetBoundary, forKey: .resetBoundary)
        try values.encodeIfPresent(supersededByGenerationID, forKey: .supersededByGenerationID)
        try values.encodeIfPresent(settledQuantity, forKey: .settledQuantity)
    }

    func hasSameStatus(as other: Self) -> Bool {
        isActive == other.isActive && administeredAt == other.administeredAt
            && lastAdjustment == other.lastAdjustment
            && supersededByGenerationID == other.supersededByGenerationID
            && settledQuantity == other.settledQuantity
    }

    func validate() throws {
        try product.validate()
        guard !(settledQuantity == false && isActive),
            resetBoundary.map({ $0.timeIntervalSinceReferenceDate.isFinite }) ?? true,
            !id.isEmpty, !eventAliases.isEmpty,
            scheduledAt.timeIntervalSinceReferenceDate.isFinite,
            administeredAt.timeIntervalSinceReferenceDate.isFinite,
            milligrams.isFinite, milligrams > 0
        else { throw StashError.invalidData }
    }
}
