import SwiftUI

struct StashLotDetailView: View {
    @Environment(StashViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false
    let lot: StashLot

    var body: some View {
        Form {
            Section(lot.name) {
                StashLotRow(
                    lot: lot, remaining: model.forecast.current.remaining[lot.id] ?? lot.openingQuantity,
                    now: model.now)
                LabeledContent(
                    "Concentration",
                    value: "\(lot.concentration.formatted(.number)) mg/\(lot.quantityUnit.label)")
                LabeledContent(
                    "Opening quantity",
                    value: "\(lot.openingQuantity.formatted(.number)) \(lot.quantityUnit.label)")
                LabeledContent("Added", value: lot.addedAt.formatted(date: .abbreviated, time: .shortened))
                if let zone = TimeZone(identifier: lot.expiryTimeZone) {
                    LabeledContent(
                        "Best before",
                        value: lot.expiresAt.addingTimeInterval(-1).formatted(
                            Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone)))
                }
            }
            Section {
                Text(
                    "Opening amounts and settled intake quantities are retained. To correct " +
                        "remaining stock, remove " +
                        "this lot and add the amount remaining now as a new lot."
                )
                Button("Remove remaining stock…", systemImage: "trash", role: .destructive) {
                    removing = true
                }
                .disabled(model.isBusy || lot.removedAt != nil)
            }
        }
        .navigationTitle("Medication details")
        .confirmationDialog("Remove remaining stock?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove remaining stock", role: .destructive) {
                Task { if await model.remove(lot) { dismiss() } }
            }
        } message: {
            Text("Past usage is retained. The remaining quantity will no longer cover future " +
                "intakes.")
        }
    }
}
