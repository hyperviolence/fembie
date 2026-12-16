import Foundation

/// Validated metadata and an owned snapshot of the exact bytes awaiting confirmation.
nonisolated struct DataImportPreview: Identifiable, Sendable {
    let id = UUID()
    let fileName: String
    let regimenCount: Int
    let injectionRecordCount: Int
    let checkInCount: Int
    let stashLotCount: Int?
    let data: Data

    init(data: Data, fileName: String) throws {
        guard data.count <= DataImportValidator.maximumFileSize else { throw DataImportError.fileTooLarge }
        // Force a copy even if a caller supplied memory-mapped or externally backed data.
        let snapshot = data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return Data() }
            return Data(bytes: baseAddress, count: bytes.count)
        }
        let export = try DataImportValidator().decodeAndValidate(snapshot)
        self.data = snapshot
        self.fileName = fileName
        regimenCount = export.regimens.count
        injectionRecordCount = Set(
            export.injectionEvents.map(\.id) + export.regimens.flatMap(\.injectionEvents).map(\.id)
        ).count
        checkInCount = export.checkIns.count
        stashLotCount = export.stash?.lots.filter { $0.removedAt == nil }.count
    }
}
