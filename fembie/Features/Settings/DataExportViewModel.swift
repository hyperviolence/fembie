import Foundation
import Observation

@MainActor
@Observable
final class DataExportViewModel {
    private(set) var isExporting = false
    private(set) var isImporting = false
    private(set) var importRevision = 0
    private(set) var pendingImport: DataImportPreview?

    @ObservationIgnored private let exporter: DataExporter
    @ObservationIgnored private let importer: DataImporter

    init(repository: any TrackingRepository) {
        exporter = DataExporter(repository: repository)
        importer = DataImporter(repository: repository)
    }

    func prepareImport(_ data: Data, fileName: String) throws {
        pendingImport = nil
        guard !isImporting else { throw CancellationError() }
        pendingImport = try DataImportPreview(data: data, fileName: fileName)
    }

    func cancelImport() {
        pendingImport = nil
    }

    func confirmImport(id: UUID) async throws {
        guard !isImporting, let preview = pendingImport, preview.id == id else {
            throw CancellationError()
        }
        // Consume before suspending so dismissal or a second tap cannot reuse this import.
        pendingImport = nil
        isImporting = true
        defer { isImporting = false }
        try await importer.importData(preview.data)
        importRevision += 1
    }

    func makeFile() async throws -> DataExportFile {
        guard !isExporting else {
            throw CancellationError()
        }

        isExporting = true
        defer { isExporting = false }
        return try await exporter.makeFile()
    }
}
