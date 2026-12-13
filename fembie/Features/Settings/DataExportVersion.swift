import Foundation

/// Decode metadata before choosing the date representation for the payload.
nonisolated struct DataExportVersion: Decodable {
    let formatVersion: Int

    private enum CodingKeys: String, CodingKey {
        case formatVersion
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Missing or null metadata is the original version 1 representation.
        formatVersion = try values.decodeIfPresent(Int.self, forKey: .formatVersion) ?? 1
    }
}
