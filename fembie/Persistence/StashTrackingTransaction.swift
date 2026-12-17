import Foundation

/// Exception-safe owner mutation, retaining byte originals if rollback itself fails.
nonisolated struct StashTrackingTransaction {
    private let originals: [(URL, Data?)]
    private let recoveryURL: URL

    init(urls: [URL], baseURL: URL) throws {
        originals = try urls.map { url in
            do { return (url, try Data(contentsOf: url)) } catch CocoaError.fileReadNoSuchFile {
                return (url, nil)
            }
        }
        recoveryURL = baseURL.appending(path: ".stash-recovery-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        do {
            for (url, data) in originals {
                if let data {
                    try data.write(to: recoveryURL.appending(path: url.lastPathComponent), options: .atomic)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: recoveryURL)
            throw error
        }
    }

    func commit(_ operation: () throws -> Void, using write: @Sendable (Data, URL) throws -> Void) throws {
        do {
            try operation()
        } catch {
            var failures: [any Error] = []
            for (url, data) in originals.reversed() {
                do {
                    if let data {
                        try write(data, url)
                    } else if FileManager.default.fileExists(atPath: url.path) {
                        try FileManager.default.removeItem(at: url)
                    }
                } catch { failures.append(error) }
            }
            if !failures.isEmpty {
                throw TrackingDataReplacementError(
                    original: error, rollbackErrors: failures, recoveryURL: recoveryURL)
            }
            try? FileManager.default.removeItem(at: recoveryURL)
            throw error
        }
        try? FileManager.default.removeItem(at: recoveryURL)
    }
}
