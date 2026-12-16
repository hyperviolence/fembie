import SwiftUI

struct DataImportConfirmationContent: View {
    let preview: DataImportPreview
    let onConfirm: () -> Void

    var body: some View {
        Form {
            Section("Selected file") {
                Label {
                    Text(preview.fileName)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "doc.text")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Regimen records") {
                    Text(preview.regimenCount, format: .number)
                        .monospacedDigit()
                }
                LabeledContent("Injection records") {
                    Text(preview.injectionRecordCount, format: .number)
                        .monospacedDigit()
                }
                if let count = preview.stashLotCount {
                    LabeledContent("Stash lots") { Text(count, format: .number) }
                }
                LabeledContent("Check-ins") {
                    Text(preview.checkInCount, format: .number)
                        .monospacedDigit()
                }
            } header: {
                Text("Backup contents")
            } footer: {
                Text("Injection records include scheduled and skipped doses.")
            }
            Section {
                VStack(alignment: .leading) {
                    Label {
                        Text("Existing data will be replaced")
                            .font(.headline)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Text(preview.stashLotCount == nil
                         ? "Stash is not included. Your stock and settled usage will be preserved; " +
                             "restored history will " +
                             "not consume it again."
                         : "Your Stash stock, usage, and opening checkpoints will be replaced, including " +
                             "an explicitly " +
                             "empty Stash.")
                    Text("""
                    Your current regimens, injection records and check-ins will be replaced. This cannot be undone.
                    """)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(role: .destructive, action: onConfirm) {
                Text("Import and replace data")
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle)
            .controlSize(.large)
            .padding()
            .background(.bar)
        }
    }
}
