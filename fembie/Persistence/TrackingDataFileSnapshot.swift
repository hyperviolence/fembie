import Foundation

nonisolated struct TrackingDataFileSnapshot {
    let url: URL
    let replacement: Data
    let original: Data?

    init(url: URL, replacement: Data) throws {
        self.url = url
        self.replacement = replacement
        do {
            original = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            original = nil
        }
    }
}
