import SwiftUI

struct SettingsDataResetSection: View {
    @Environment(RegimenViewModel.self) private var regimen
    @Environment(CheckInViewModel.self) private var wellbeing
    @Environment(LevelsNotificationViewModel.self) private var notifications
    @Environment(RegimenNotificationViewModel.self) private var regimenNotifications
    @State private var confirmRegimenReset = false
    @State private var confirmWellbeingReset = false
    @State private var isResetting = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var completionMessage: String?

    var body: some View {
        Section {
            Button("Reset local regimen data...", systemImage: "trash", role: .destructive) {
                confirmRegimenReset = true
            }
            .disabled(isResetting || regimen.isBusy)
            .confirmationDialog("Reset local regimen data?", isPresented: $confirmRegimenReset,
                                titleVisibility: .visible) {
                Button("Reset local regimen data", role: .destructive) {
                    reset(regimenData: true)
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(
                    """
                    This permanently deletes your saved regimen and all dose history and adjustments, and \
                    cancels its level alerts and dose reminders. This cannot be undone.
                    """
                )
            }

            Button("Reset local wellbeing data...", systemImage: "trash", role: .destructive) {
                confirmWellbeingReset = true
            }
            .disabled(isResetting || wellbeing.isBusy)
            .confirmationDialog("Reset local wellbeing data?", isPresented: $confirmWellbeingReset,
                                titleVisibility: .visible) {
                Button("Reset local wellbeing data", role: .destructive) {
                    reset(regimenData: false)
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(
                    """
                    This permanently deletes all your wellbeing check-ins, including mood, libido, and energy \
                    history. This cannot be undone.
                    """
                )
            }
        } footer: {
            if isResetting {
                Text("Resetting data…")
            } else if let completionMessage {
                Text(completionMessage)
            }
        }
        .alert("Could not reset data", isPresented: $showError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private func reset(regimenData: Bool) {
        guard !isResetting else { return }
        isResetting = true
        completionMessage = nil
        Task {
            defer { isResetting = false }
            do {
                if regimenData {
                    try await regimen.resetData()
                    await regimenNotifications.refresh(regimen: nil)
                    await notifications.refresh(input: LevelsPredictionInput(regimen: nil))
                    completionMessage = "Regimen data reset."
                } else {
                    try await wellbeing.resetData()
                    completionMessage = "Wellbeing data reset."
                }
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}
