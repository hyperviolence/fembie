import SwiftUI

struct StashPreferencesView: View {
    @Environment(StashViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: StashPreferences

    init(preferences: StashPreferences) { _draft = State(initialValue: preferences) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Running low") {
                    StashLeadTimeEditor(title: "Depletion lead", lead: $draft.depletionLead)
                }
                Section("Expiry") {
                    Toggle("Warn when medication is expiring", isOn: $draft.expiryWarningsEnabled)
                    if draft.expiryWarningsEnabled {
                        StashLeadTimeEditor(title: "Expiry lead", lead: $draft.expiryLead)
                    }
                }
                Section {
                    Toggle("Send Stash notifications", isOn: $draft.notificationsEnabled)
                    if let message = model.notificationMessage { Text(message).foregroundStyle(.secondary) }
                } footer: {
                    Text(
                        "Warnings remain visible in Stash and Levels without notification permission. " +
                            "Months use calendar " +
                            "arithmetic. Open the app regularly to refresh the shared notification " +
                                "queue."
                    )
                }
            }
            .navigationTitle("Stash reminders")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await model.savePreferences(draft) { dismiss() } } }.disabled(
                        model.isBusy)
                }
            }
        }
    }
}
