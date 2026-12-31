import SwiftUI

struct RegimenFormSection: View {
    @Bindable var model: RegimenViewModel
    let onSaved: () -> Void
    private let enabledTypes: Set<EstradiolType> = [
        .estradiolEnanthate, .estradiolValerate, .estradiolUndecyclate, .estradiolGel
    ]
    private let enabledRoutes: Set<EstradiolRoute> = [.intramuscular, .subcutaneous, .transdermal]

    var body: some View {
        Section {
            Picker("Regimen type", selection: $model.selectedSubstance) {
                ForEach(RegimenSubstance.allCases) { substance in
                    Text(substance.displayName).tag(substance)
                }
            }
            .disabled(model.isEditing)
            if model.selectedSubstance == .estradiol {
                Picker("Formulation", selection: $model.selectedEster) {
                    ForEach(EstradiolType.allCases.filter { enabledTypes.contains($0) }) { ester in
                        Text(ester.displayName).tag(ester)
                    }
                }
            } else {
                LabeledContent("Formulation", value: RegimenSubstance.progesteroneFormulation)
                ProgesteroneModelNotice()
            }
            Picker("Event color", selection: $model.selectedColor) {
                Text("Default").tag(nil as RegimenColor?)
                ForEach(RegimenColor.allCases) { color in
                    Label {
                        Text(color.label)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .foregroundStyle(color.color)
                    }
                    .tag(Optional(color))
                }
            }
            .pickerStyle(.navigationLink)
            if model.selectedSubstance == .estradiol {
                Picker("Route", selection: $model.selectedRoute) {
                    ForEach(EsterRoutes.getRoutes(ester: model.selectedEster).filter { enabledRoutes.contains($0) }) {
                        Text($0.displayName).tag($0)
                    }
                }
            if model.selectedEster == .estradiolUndecyclate, model.selectedRoute == .subcutaneous {
                UndecylateSubcutaneousNotice()
            }
            if ValerateSubcutaneousNotice.applies(ester: model.selectedEster, route: model.selectedRoute) {
                ValerateSubcutaneousNotice()
            }
            } else {
                LabeledContent("Route", value: "Oral")
            }
            if model.supportsInjectionSides {
                InjectionSideSettings(model: model)
            }
            TextField(model.selectedSubstance == .estradiol && model.selectedEster == .estradiolGel
                      ? "Estradiol per application (mg)" : "Dose (mg)", text: $model.dose)
                .keyboardType(.decimalPad)
            if model.selectedSubstance == .estradiol, model.selectedEster == .estradiolGel {
                Text("Enter the milligrams of estradiol contained in each gel application, not the weight of the gel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Interval unit", selection: $model.intervalUnit) {
                ForEach(RegimenIntervalUnit.allCases, id: \.self) { unit in
                    Text(unit.label).tag(unit)
                }
            }
            .pickerStyle(.segmented)
            TextField(model.intervalUnit.fieldLabel, text: $model.interval).keyboardType(.decimalPad)
            DatePicker("First dose", selection: $model.firstInjection)
            Toggle("Effective until", isOn: $model.hasEffectiveUntil)
            if model.hasEffectiveUntil {
                DatePicker("End date", selection: $model.effectiveUntil, in: model.firstInjection...)
            }
            Button(model.isEditing ? "Update regimen" : "Add regimen") {
                Task {
                    if await model.saveRegimen() { onSaved() }
                }
            }
                .disabled(!model.canSave)
        } header: {
            Text(model.isEditing ? "Edit regimen" : "New regimen")
        } footer: {
            if let message = model.validationMessage {
                Text(message)
            } else {
                Text("Date ranges may overlap. Each regimen keeps its own dose schedule and adjustments.")
            }
        }
        .disabled(model.isBusy)
    }
}
