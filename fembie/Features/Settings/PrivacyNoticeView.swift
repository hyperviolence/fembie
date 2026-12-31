import SwiftUI

struct PrivacyNoticeView: View {
    private let privacyPolicyURL = URL(
        string: "https://github.com/hyperviolence/fembie/blob/main/Docs/PrivacyPolicy.md")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text("""
                    fembie stores and processes your data locally by default. Notifications are scheduled on \
                    your device.

                    If you manually enable iCloud Sync in Settings, your regimens, dose history, wellbeing \
                    check-ins, lab results, and saved preferences are also stored in your private iCloud account \
                    through Apple’s CloudKit service and synced to your other opted-in devices. Notification \
                    permission remains specific to each device.

                    You can turn off sync at any time. This stops future syncs; it does not delete data already \
                    stored on your devices or in iCloud. fembie does not send your data to an analytics or \
                    advertising service.
                    """)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)

                if let privacyPolicyURL {
                    Link("Read the full privacy policy", destination: privacyPolicyURL)
                        .padding(.top)
                }
            }
            .padding()
        }
        .navigationTitle("Privacy notice")
        .navigationBarTitleDisplayMode(.inline)
    }
}
