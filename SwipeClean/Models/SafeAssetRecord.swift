import Foundation
import Photos
import SwiftData

/// Persists media identifiers that the user marked as "Always Keep / Safe".
/// These items are automatically excluded from future cleanup decks.
@Model
final class SafeAssetRecord {
    @Attribute(.unique) var localIdentifier: String
    var dateAdded: Date
    var creationDate: Date?
    var mediaTypeRaw: Int
    var byteSize: Int64

    init(
        localIdentifier: String,
        dateAdded: Date = Date(),
        creationDate: Date? = nil,
        mediaTypeRaw: Int = PHAssetMediaType.image.rawValue,
        byteSize: Int64 = 0
    ) {
        self.localIdentifier = localIdentifier
        self.dateAdded = dateAdded
        self.creationDate = creationDate
        self.mediaTypeRaw = mediaTypeRaw
        self.byteSize = byteSize
    }

    var isVideo: Bool {
        mediaTypeRaw == PHAssetMediaType.video.rawValue
    }
}
