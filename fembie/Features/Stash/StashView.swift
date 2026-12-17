import SwiftUI

struct StashView: View {
    @Environment(StashViewModel.self) private var model
    @State private var adding = false
    @State private var preferences = false
    @State private var resetting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Estimated stock remaining")
                        .font(.headline)
                    Text(
                        "Enter the amount remaining now. The next intake after addition consumes " +
                            "stock, whether manually " +
                            "recorded or assumed taken. Skipped doses consume nothing."
                    )
                    .foregroundStyle(.secondary)
                }
                if let error = model.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                        Button("Retry loading", systemImage: "arrow.clockwise") {
                            Task { await model.refresh() }
                        }
                    }
                }
                StashWarningsSection()
                Section("Medication") {
                    ForEach(model.visibleLots) { lot in
                        NavigationLink(value: lot.id) {
                            StashLotRow(
                                lot: lot,
                                remaining: model.forecast.current.remaining[lot.id] ?? lot.openingQuantity,
                                now: model.now)
                        }
                    }
                    if model.visibleLots.isEmpty {
                        ContentUnavailableView(
                            "No stock added", systemImage: "pills",
                            description: Text(
                                "Add estradiol injection or gel, or oral progesterone, to estimate remaining " +
                                    "coverage."
                            ))
                    }
                    Button("Add medication", systemImage: "plus") { adding = true }
                        .disabled(model.isBusy)
                }
                if !model.forecast.current.deficits.isEmpty {
                    Section("Usage without allocated stock") {
                        Text(
                            "Some estimated intakes were not covered by compatible, unexpired stock " +
                                "available at the time. " +
                                "Later stock does not erase these historical shortages."
                        )
                        .foregroundStyle(.secondary)
                        LabeledContent("Uncovered intake records") {
                            Text(model.forecast.current.deficits.count, format: .number)
                        }
                    }
                }
                Section {
                    Button("Warnings and reminders", systemImage: "bell") { preferences = true }
                    Button("Reset Stash…", systemImage: "trash", role: .destructive) { resetting = true }
                        .disabled(model.isBusy)
                } footer: {
                    Text(
                        "Estimates include assumed doses. Update stock if actual use differs, and " +
                            "open fembie regularly " +
                            "to refresh queued reminders."
                    )
                }
            }
            .navigationTitle("Stash")
            .navigationDestination(for: UUID.self) { id in
                if let lot = model.state.lots.first(where: { $0.id == id }) { StashLotDetailView(lot: lot) }
            }
            .toolbar { Button("Add medication", systemImage: "plus") { adding = true } }
            .refreshable { await model.refresh() }
            .sheet(isPresented: $adding) { StashLotForm() }
            .sheet(isPresented: $preferences) { StashPreferencesView(preferences: model.state.preferences) }
            .confirmationDialog(
                "Reset all Stash stock and usage?", isPresented: $resetting, titleVisibility: .visible
            ) {
                Button("Reset Stash", role: .destructive) { Task { await model.reset() } }
            } message: {
                Text(
                    "This clears Stash inventory and its usage history. Your regimens remain " +
                        "saved. Earlier scheduled " +
                        "intakes will not consume newly added stock."
                )
            }
        }
    }
}
