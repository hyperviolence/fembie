import SwiftUI

struct AddIndividualDoseView: View {
    @Environment(RegimenViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var substance: RegimenSubstance = .estradiol
    @State private var ester: EstradiolType = .estradiolEnanthate
    @State private var route: EstradiolRoute = .intramuscular
    @State private var color: RegimenColor?
    @State private var date = Date()
    @State private var dose = ""
    @State private var recordsSide = false
    @State private var injectionSide: InjectionSide = .left
    @State private var errorMessage: String?

    var body: some View {
        let formulations = EstradiolType.allCases.filter { type in
            EsterRoutes.getRoutes(ester: type).contains {
                LevelsPredictionCalculator.model(ester: type.displayName, route: $0) != nil
            }
        }
        let routes = EsterRoutes.getRoutes(ester: ester).filter {
            LevelsPredictionCalculator.model(ester: ester.displayName, route: $0) != nil
        }
        NavigationStack {
            Form {
                Section {
                    Picker("Regimen type", selection: $substance) {
                        ForEach(RegimenSubstance.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    if substance == .estradiol {
                    Picker("Formulation", selection: $ester) {
                        ForEach(formulations) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Picker("Route", selection: $route) {
                        ForEach(routes) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    if ester == .estradiolUndecyclate, route == .subcutaneous {
                        UndecylateSubcutaneousNotice()
                    }
                    if ValerateSubcutaneousNotice.applies(ester: ester, route: route) {
                        ValerateSubcutaneousNotice()
                    }
                    } else {
                        LabeledContent("Formulation", value: RegimenSubstance.progesteroneFormulation)
                        LabeledContent("Route", value: "Oral")
                        ProgesteroneModelNotice()
                    }
                    if substance == .estradiol, route == .intramuscular || route == .subcutaneous {
                        Toggle("Track injection side", isOn: $recordsSide)
                        if recordsSide {
                            Picker("Injection side", selection: $injectionSide) {
                                ForEach(InjectionSide.allCases) { side in
                                    Text(side.label).tag(side)
                                }
                            }
                        }
                    }
                    DatePicker("Dose date", selection: $date)
                    TextField("Dose (mg)", text: $dose)
                        .keyboardType(.decimalPad)
                    Picker("Event color", selection: $color) {
                        Text("Default").tag(nil as RegimenColor?)
                        ForEach(RegimenColor.allCases) { option in
                            Label {
                                Text(option.label)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(option.color)
                            }
                            .tag(Optional(option))
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text(
                        """
                        Records one dose without creating a recurring regimen. Past doses are recorded as taken; \
                        future doses are scheduled.
                        """
                    )
                }
                if substance == .estradiol, ester == .estradiolGel {
                    Text("Enter milligrams of estradiol, not the weight of the gel.")
                        .font(.caption)
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .disabled(model.isBusy)
            .navigationTitle("Add individual dose")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(model.isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            do {
                                try await model.addStandaloneDose(ester: ester,
                                                                  route: substance == .progesterone ? .oral : route,
                                                                  date: date,
                                                                  doseText: dose, color: color, substance: substance,
                                                                  injectionSide: recordsSide
                                                                    && substance == .estradiol
                                                                    && [.intramuscular, .subcutaneous].contains(route)
                                                                    ? injectionSide : nil)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }
                    .disabled(dose.isEmpty || model.isBusy)
                }
            }
            .interactiveDismissDisabled(model.isBusy)
            .onChange(of: ester) { _, value in
                if let firstRoute = EsterRoutes.getRoutes(ester: value).first(where: {
                    LevelsPredictionCalculator.model(ester: value.displayName, route: $0) != nil
                }) {
                    route = firstRoute
                }
            }
        }
    }
}
