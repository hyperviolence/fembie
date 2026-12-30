import SwiftUI

struct RecordTakenDoseView: View {
    private enum TakenTime: String, CaseIterable, Identifiable {
        case now = "Taken now"
        case scheduled = "Taken in time"
        case custom = "Taken at custom time"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Bindable var model: RegimenViewModel
    let event: InjectionEvent
    @State private var selectedTime: TakenTime = .now
    @State private var customTime: Date
    @State private var side: InjectionSide
    @State private var saveError: String?
    @State private var sideEdited = false

    init(model: RegimenViewModel, event: InjectionEvent) {
        self.model = model
        self.event = event
        _customTime = State(initialValue: min(event.scheduledAt, Date()))
        _side = State(initialValue: model.suggestedInjectionSide(for: event) ?? .left)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Time taken", selection: $selectedTime) {
                        ForEach(TakenTime.allCases) { option in
                            Text(option.rawValue).tag(option)
                                .disabled(option == .scheduled && event.scheduledAt > Date())
                        }
                    }
                    .pickerStyle(.inline)
                    if selectedTime == .custom {
                        DatePicker("Date and time", selection: $customTime, in: ...Date())
                    }
                    if model.canRecordInjectionSide(for: event) {
                        Picker("Injection side", selection: Binding(
                            get: { side }, set: { newSide in
                                side = newSide
                                sideEdited = true
                            }
                        )) {
                            ForEach(InjectionSide.allCases) { option in
                                Text(option.label).tag(option)
                            }
                        }
                    }
                } footer: {
                    Text("Choose when the dose was taken. Future doses can be recorded when taken.")
                }
                if let saveError {
                    Text(saveError).foregroundStyle(.red)
                }
            }
            .navigationTitle("Record dose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            let adjustment: InjectionAdjustment
                            switch selectedTime {
                            case .now: adjustment = .moved(actualAt: Date())
                            case .scheduled: adjustment = .confirmed
                            case .custom: adjustment = .moved(actualAt: customTime)
                            }
                            let chosenSide = model.canRecordInjectionSide(for: event) ? side : nil
                            if await model.setAdjustment(eventID: event.id, to: adjustment,
                                                         injectionSide: chosenSide, preserveConfirmationTime: false) {
                                dismiss()
                            } else {
                                saveError = model.alertMessage ?? "Could not save this dose."
                            }
                        }
                    }
                }
            }
            .onAppear { updateSuggestedSide() }
            .onChange(of: selectedTime) { updateSuggestedSide() }
            .onChange(of: customTime) { updateSuggestedSide() }
            .disabled(model.isBusy)
            .interactiveDismissDisabled(model.isBusy)
        }
    }

    private func updateSuggestedSide() {
        guard !sideEdited else { return }
        var adjusted = event
        switch selectedTime {
        case .now: adjusted.adjustment = .moved(actualAt: Date())
        case .scheduled: adjusted.adjustment = .confirmed
        case .custom: adjusted.adjustment = .moved(actualAt: customTime)
        }
        side = model.suggestedInjectionSide(for: adjusted) ?? .left
    }
}
