import SwiftUI
import UniformTypeIdentifiers

struct LevelsAnalysisExportSection: View {
    @Environment(RegimenViewModel.self) private var regimens
    @Environment(CheckInViewModel.self) private var checkIns
    @Environment(LabResultsViewModel.self) private var labResults
    @State private var exportFile: DataExportFile?
    @State private var isExporting = false
    @State private var showExporter = false
    @State private var showPrompt = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Button("Export levels and wellbeing…", systemImage: "square.and.arrow.up") {
                Task { await prepareExport() }
            }
            .disabled(isExporting || checkIns.isBusy || !regimens.hasLoaded || regimens.loadError != nil)

            Button("Analysis prompt", systemImage: "text.bubble") {
                showPrompt = true
            }
        } footer: {
            Text("Export estimated graph values and wellbeing check-ins as JSON for analysis.")
        }
        .sheet(isPresented: $showPrompt) {
            LevelsAnalysisPromptView()
        }
        .fileExporter(isPresented: $showExporter, item: exportFile, contentTypes: [.json],
                      defaultFilename: exportFile?.fileName) { result in
            if case .failure(let error) = result { errorMessage = error.localizedDescription }
            exportFile = nil
        } onCancellation: {
            exportFile = nil
        }
        .alert("Could not export levels", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func prepareExport() async {
        guard !isExporting, !checkIns.isBusy else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            exportFile = try await LevelsAnalysisExportPreparer().makeFile(
                regimens: regimens, checkIns: checkIns, labResults: labResults)
            showExporter = true
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
