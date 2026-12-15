import SwiftUI

struct DelayPopover: View {
    let event: InjectionEvent
    @Binding var isPresented: Bool
    @Bindable var model: RegimenViewModel
    @State private var delayedUntil = Date()
    @State private var side: InjectionSide = .left
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("New date and time", selection: $delayedUntil)
                if model.canRecordInjectionSide(for: event), delayedUntil <= model.now {
                    Picker("Injection side", selection: $side) {
                        ForEach(InjectionSide.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                }
                if let saveError {
                    Text(saveError).foregroundStyle(.red)
                }
            }
            .navigationTitle("Move dose")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isPresented = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            let recordedSide = model.canRecordInjectionSide(for: event) && delayedUntil <= model.now
                                ? side : nil
                            if await model.setAdjustment(eventID: event.id, to: .moved(actualAt: delayedUntil),
                                                         injectionSide: recordedSide) {
                                isPresented = false
                            } else {
                                saveError = model.alertMessage
                            }
                        }
                    }
                }
            }
            .disabled(model.isBusy)
            .onAppear { updateSuggestedSide() }
            .onChange(of: delayedUntil) { updateSuggestedSide() }
        }
        .presentationCompactAdaptation(.sheet)
    }

    private func updateSuggestedSide() {
        var moved = event
        moved.adjustment = .moved(actualAt: delayedUntil)
        side = model.suggestedInjectionSide(for: moved) ?? .left
    }
}
