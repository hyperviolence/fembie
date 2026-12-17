import SwiftUI

struct StashLotForm: View {
    @Environment(StashViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = StashLotDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section("Medication") {
                    Picker("Type", selection: $draft.form) {
                        Text("Estradiol injection").tag(StashProduct.Form.injection)
                        Text("Estradiol gel").tag(StashProduct.Form.gel)
                        Text("Oral progesterone").tag(StashProduct.Form.oralProgesterone)
                    }
                    if draft.form == .injection {
                        Picker("Ester", selection: $draft.ester) {
                            ForEach([
                                EstradiolType.estradiolEnanthate, .estradiolValerate, .estradiolUndecyclate
                            ]) { value in
                                Text(value.displayName).tag(value)
                            }
                        }
                    }
                    TextField("Name or package label", text: $draft.name)
                }
                Section {
                    if draft.form == .gel {
                        Picker("Quantity unit", selection: $draft.unit) {
                            Text("mL — concentration in mg/mL").tag(StashLot.Unit.milliliters)
                            Text("g — concentration in mg/g").tag(StashLot.Unit.grams)
                        }
                    }
                    TextField("Quantity remaining now", value: $draft.quantity, format: .number)
                        .keyboardType(.decimalPad)
                    TextField(
                        draft.form == .oralProgesterone
                            ? "mg per whole capsule" : "Concentration, mg per \(draft.unit.label)",
                        value: $draft.concentration, format: .number
                    )
                    .keyboardType(.decimalPad)
                    DatePicker("Best before", selection: $draft.bestBefore, displayedComponents: .date)
                } header: {
                    Text("Remaining stock")
                } footer: {
                    Text(
                        draft.form == .oralProgesterone
                            ? "Enter a whole capsule count. Capsules are not automatically divided to " +
                                "satisfy a smaller " +
                                "dose."
                            : "Use matching units for quantity and concentration. Gel mass and volume " +
                                "are not converted " +
                                "using an assumed density."
                    )
                }
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add medication")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { if await model.add(draft) { dismiss() } } }.disabled(model.isBusy)
                }
            }
            .onChange(of: draft.form) { _, value in
                draft.unit = value == .oralProgesterone ? .units : .milliliters
            }
        }
    }

}
