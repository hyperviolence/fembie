import SwiftUI

struct StashLotRow: View {
    let lot: StashLot
    let remaining: Double
    let now: Date

    var body: some View {
        VStack(alignment: .leading) {
            Text(lot.name).bold()
            Text(lot.product.formulation).font(.subheadline)
            Text(
                "Estimated remaining: \(remaining.formatted(.number.precision(.fractionLength(0...2)))) " +
                    "\(lot.quantityUnit.label)"
            )
            .foregroundStyle(.secondary)
            if lot.expiresAt <= now {
                Label("Expired — excluded from future coverage", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
