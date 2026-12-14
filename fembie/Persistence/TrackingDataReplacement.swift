import Foundation

/// Exception-safe replacement of tracking files; does not provide crash-atomic multi-file writes.
nonisolated struct TrackingDataReplacement {
    private let files: [TrackingDataFileSnapshot]
    private let baseURL: URL

    init(files: [(URL, Data)], baseURL: URL) throws {
        self.baseURL = baseURL
        self.files = try files.map { url, replacement in
            try TrackingDataFileSnapshot(url: url, replacement: replacement)
        }
    }

    func commit(using write: @Sendable (Data, URL) throws -> Void) throws {
        let manager = FileManager.default
        let recoveryURL = baseURL.appending(path: ".restore-\(UUID())", directoryHint: .isDirectory)
        try manager.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        do {
            for file in files {
                if let original = file.original {
                    try original.write(to: recoveryURL.appending(path: file.url.lastPathComponent), options: .atomic)
                }
            }
        } catch {
            try? manager.removeItem(at: recoveryURL)
            throw error
        }
        var attempted = 0
        do {
            for file in files {
                attempted += 1
                try write(file.replacement, file.url)
            }
        } catch {
            var rollbackErrors: [any Error] = []
            for file in files.prefix(attempted).reversed() {
                do {
                    if let original = file.original {
                        try write(original, file.url)
                    } else {
                        do {
                            try manager.removeItem(at: file.url)
                        } catch CocoaError.fileNoSuchFile {
                            // A write can fail before creating a previously missing file.
                        }
                    }
                } catch {
                    rollbackErrors.append(error)
                }
            }
            if !rollbackErrors.isEmpty {
                // Keep the byte-for-byte originals for manual recovery if rollback itself failed.
                throw TrackingDataReplacementError(original: error, rollbackErrors: rollbackErrors,
                                                   recoveryURL: recoveryURL)
            }
            try? manager.removeItem(at: recoveryURL)
            throw error
        }
        try? manager.removeItem(at: recoveryURL)
    }
}
