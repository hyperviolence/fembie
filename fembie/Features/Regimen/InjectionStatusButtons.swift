import SwiftUI

struct InjectionStatusButtons: View {
    @Bindable var model: RegimenViewModel
    let event: InjectionEvent
    @Binding var showingTaken: Bool

    var body: some View {
        Button("Taken") { showingTaken = true }
        Button("Skipped") {
            Task { await model.setAdjustment(eventID: event.id, to: .skipped) }
        }
        .disabled(event.adjustment == .skipped)
    }
}
