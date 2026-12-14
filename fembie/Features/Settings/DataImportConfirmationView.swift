import SwiftUI

struct DataImportConfirmationView: View {
    let preview: DataImportPreview
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            DataImportConfirmationContent(preview: preview, onConfirm: onConfirm)
                .navigationTitle("Import backup")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
        }
    }
}
