import SwiftUI

struct RecordInjectionSideView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: RegimenViewModel
    let event: InjectionEvent
    @State private var side: InjectionSide
    @State private var saveError: String?

    init(model: RegimenViewModel, event: InjectionEvent) {
        self.model = model
        self.event = event
        _side = State(initialValue: model.suggestedInjectionSide(for: event) ?? .left)
    }

    var body: some View {
        let isRecorded = InjectionSideRotation.actualDate(of: event, now: model.now) != nil
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Scheduled dose",
                                   value: event.scheduledAt.formatted(date: .abbreviated, time: .shortened))
                    Picker("Injection side", selection: $side) {
                        ForEach(InjectionSide.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } footer: {
                    Text("Choose the side used for this injection. You can correct it later.")
                }
                if let saveError {
                    Text(saveError).foregroundStyle(.red)
                }
            }
            .navigationTitle(isRecorded ? "Injection side" : "Record dose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isRecorded ? "Save" : "Taken") {
                        Task {
                            let adjustment = isRecorded ? event.adjustment : InjectionAdjustment.confirmed
                            if await model.setAdjustment(eventID: event.id, to: adjustment, injectionSide: side) {
                                dismiss()
                            } else {
                                saveError = model.alertMessage
                            }
                        }
                    }
                }
            }
            .disabled(model.isBusy)
            .interactiveDismissDisabled(model.isBusy)
        }
    }
}
