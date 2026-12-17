import Foundation
import Testing

@testable import fembie

struct StashAllocatorTests {
    private let fixture = StashTestSupport.self
    private let allocator = StashAllocator()

    @Test func sharedPoolFEFOAndDeterminism() {
        let early = fixture.lot(quantity: 1, expiry: 10)
        let late = fixture.lot(quantity: 1, expiry: 20)
        let first = fixture.intake(day: 1, milligrams: 15)
        let second = fixture.intake(day: 2, milligrams: 10)
        let result = allocator.allocate(lots: [late, early], intakes: [second, first])
        #expect(result.allocations[first.id]?[early.id] == 1)
        #expect(result.allocations[first.id]?[late.id] == 0.5)
        #expect(result.deficits[second.id] == 5)
        #expect(result == allocator.allocate(lots: [early, late], intakes: [first, second]))
    }

    @Test func laterOpeningCannotPayOldDeficitAndExpiryUsesIntakeTime() {
        let opening = fixture.lot(quantity: 1, expiry: 2)
        let later = fixture.lot(quantity: 100, opened: 3)
        let intake = fixture.intake(day: 2, milligrams: 5)
        let result = allocator.allocate(lots: [opening, later], intakes: [intake])
        #expect(result.deficits[intake.id] == 5)
        #expect(result.remaining[later.id] == 100)
    }

    @Test func distinctEstersNeverSubstitute() {
        let other = StashProduct(form: .injection, formulation: EstradiolType.estradiolValerate.displayName)
        let lot = fixture.lot(product: other)
        let intake = fixture.intake(day: 1, milligrams: 5)
        #expect(allocator.allocate(lots: [lot], intakes: [intake]).deficits[intake.id] == 5)
    }

    @Test func wholeCapsulesAndMixedStrengthExactCombination() {
        let product = StashProduct(
            form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
        let early = fixture.lot(quantity: 1, expiry: 10, concentration: 200, product: product, unit: .units)
        let late = fixture.lot(quantity: 2, expiry: 20, concentration: 150, product: product, unit: .units)
        let intake = fixture.intake(day: 1, milligrams: 300, product: product)
        let result = allocator.allocate(lots: [early, late], intakes: [intake])
        #expect(result.deficits.isEmpty)
        #expect(result.remaining[early.id] == 1)
        #expect(result.remaining[late.id] == 0)
        let half = fixture.intake(day: 1, milligrams: 50, product: product)
        #expect(allocator.allocate(lots: [early], intakes: [half]).deficits[half.id] == 50)
    }

    @Test func mixedWholeStrengthSolutionIsKnown() {
        let product = StashProduct(
            form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
        let first = fixture.lot(quantity: 1, concentration: 200, product: product, unit: .units)
        let second = fixture.lot(quantity: 1, concentration: 300, product: product, unit: .units)
        let intake = fixture.intake(day: 1, milligrams: 500, product: product)
        let result = allocator.allocate(lots: [first, second], intakes: [intake])
        #expect(result.deficits.isEmpty)
        #expect(result.incompatible.isEmpty)
    }

    @Test func gelsUseMassOrVolumeWithoutDensityConversion() throws {
        let gel = StashProduct(form: .gel, formulation: EstradiolType.estradiolGel.displayName)
        let mass = fixture.lot(quantity: 10, concentration: 2, product: gel, unit: .grams)
        let volume = fixture.lot(quantity: 10, concentration: 1, product: gel, unit: .milliliters)
        try mass.validate()
        try volume.validate()
        let intake = fixture.intake(day: 1, milligrams: 4, product: gel)
        #expect(allocator.allocate(lots: [mass], intakes: [intake]).remaining[mass.id] == 8)
        #expect(allocator.allocate(lots: [volume], intakes: [intake]).remaining[volume.id] == 6)
    }

    @Test func invalidProductsAndDimensionsAreRejected() {
        let oral = StashProduct(form: .injection, formulation: EstradiolType.estradiolOral.displayName)
        #expect(throws: StashError.self) { try fixture.lot(product: oral).validate() }
        #expect(throws: StashError.self) { try fixture.lot(unit: .grams).validate() }
        #expect(throws: StashError.self) { try fixture.lot(quantity: -.infinity).validate() }
    }

    @Test func divisibleUnitsRetainFEFOPreferenceAndConserveStock() {
        let product = StashProduct(
            form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
        var fractional = fixture.lot(
            quantity: 1, expiry: 10, concentration: 100, product: product, unit: .units)
        fractional.permitsFractionalUnits = true
        let whole = fixture.lot(
            quantity: 1, expiry: 20, concentration: 100, product: product, unit: .units)
        let intake = fixture.intake(day: 1, milligrams: 100, product: product)
        let result = allocator.allocate(lots: [whole, fractional], intakes: [intake])
        #expect(result.deficits.isEmpty)
        #expect(result.remaining[fractional.id] == 0)
        #expect(result.remaining[whole.id] == 1)
        fractional.expiresAt = fixture.date(30)
        let laterFraction = allocator.allocate(lots: [whole, fractional], intakes: [intake])
        #expect(laterFraction.remaining[whole.id] == 0)
        #expect(laterFraction.remaining[fractional.id] == 1)
    }

    @Test func exhaustedMixedUnitSearchNeverPromisesAnApproximateSolution() {
        let product = StashProduct(
            form: .oralProgesterone, formulation: RegimenSubstance.progesteroneFormulation)
        var fractional = fixture.lot(
            quantity: 1, concentration: 100, product: product, unit: .units)
        fractional.permitsFractionalUnits = true
        let whole = (0..<20).map { _ in
            fixture.lot(quantity: 1_000, concentration: 100, product: product, unit: .units)
        }
        let lots = [fractional] + whole
        let result = StashWholeUnitAllocator().allocate(
            milligrams: 1_000, lots: lots,
            remaining: Dictionary(uniqueKeysWithValues: lots.map { ($0.id, $0.openingQuantity) }))
        #expect(result.searchExhausted)
        #expect(result.quantities == nil)
    }
}
