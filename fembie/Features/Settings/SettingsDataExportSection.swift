import SwiftUI
import UniformTypeIdentifiers

struct SettingsDataExportSection: View {
    @Environment(DataExportViewModel.self) private var model
    @State private var exportFile: DataExportFile?
    @State private var isFileExporterPresented = false
    @State private var isFileImporterPresented = false
    @State private var showError = false
    @State private var errorTitle = ""
    @State private var errorMessage = ""
    @State private var showImportSuccess = false
    @State private var isImportConfirmationVisible = false
    @State private var importResult: Result<Void, any Error>?

    var body: some View {
        Section {
            Button("Export data...", systemImage: "tray.and.arrow.up") {
                prepareExport()
            }
            .disabled(model.isExporting || model.isImporting)

            Button("Import data...", systemImage: "tray.and.arrow.down") {
                isFileImporterPresented = true
            }
            .disabled(model.isExporting || model.isImporting)
            .sheet(item: Binding(
                get: { model.pendingImport },
                set: { if $0 == nil { model.cancelImport() } }
            ), onDismiss: {
                isImportConfirmationVisible = false
                presentImportResult()
            }, content: { preview in
                DataImportConfirmationView(preview: preview) {
                    performImport(id: preview.id)
                } onCancel: {
                    model.cancelImport()
                }
            })
            .alert(errorTitle, isPresented: $showError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage)
            }
            .alert("Import complete", isPresented: $showImportSuccess) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Your regimen, injection, and check-in data was imported.")
            }
        } footer: {
            if model.isExporting {
                Text("Preparing export…")
            } else if model.isImporting {
                Text("Validating and importing…")
            } else {
                Text("Importing replaces existing regimen, injection, and check-in data.")
            }
        }
        .fileExporter(
            isPresented: $isFileExporterPresented,
            item: exportFile,
            contentTypes: [.json],
            defaultFilename: exportFile?.fileName
        ) { result in
            if case .failure(let error) = result {
                present(error, title: "Could not export data")
            }
            exportFile = nil
        } onCancellation: {
            exportFile = nil
        }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.json]) { result in
            receiveImport(result)
        }
    }

    private func prepareExport() {
        Task {
            do {
                exportFile = try await model.makeFile()
                isFileExporterPresented = true
            } catch is CancellationError {
                return
            } catch {
                present(error, title: "Could not export data")
            }
        }
    }

    private func receiveImport(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            let data = try Data(contentsOf: url)
            try model.prepareImport(data, fileName: url.lastPathComponent)
            isImportConfirmationVisible = true
        } catch {
            model.cancelImport()
            present(error, title: "Could not import data")
        }
    }

    private func performImport(id: UUID) {
        Task {
            do {
                try await model.confirmImport(id: id)
                importResult = .success(())
            } catch is CancellationError {
                return
            } catch {
                importResult = .failure(error)
            }
            // A fast repository may finish while the sheet is still dismissing.
            if !isImportConfirmationVisible { presentImportResult() }
        }
    }

    private func presentImportResult() {
        guard let importResult else { return }
        self.importResult = nil
        switch importResult {
        case .success:
            showImportSuccess = true
        case .failure(let error):
            present(error, title: "Could not import data")
        }
    }

    private func present(_ error: any Error, title: String) {
        errorTitle = title
        errorMessage = error.localizedDescription
        showError = true
    }
}
