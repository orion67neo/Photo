import Foundation
import Photos

enum MediaKind: String, Sendable {
    case photo
    case livePhoto
    case video
    case screenshot

    var displayBadge: String? {
        switch self {
        case .photo:
            return nil
        case .livePhoto:
            return "LIVE"
        case .video:
            return "VIDEO"
        case .screenshot:
            return "SCREENSHOT"
        }
    }
}

extension PHAsset {
    var isLivePhoto: Bool {
        mediaType == .image && mediaSubtypes.contains(.photoLive)
    }

    var isScreenshot: Bool {
        mediaType == .image && mediaSubtypes.contains(.photoScreenshot)
    }

    var isVideo: Bool {
        mediaType == .video
    }

    var mediaKind: MediaKind {
        if isVideo {
            return .video
        }
        if isLivePhoto {
            return .livePhoto
        }
        if isScreenshot {
            return .screenshot
        }
        return .photo
    }

    var resolutionText: String {
        "\(pixelWidth) × \(pixelHeight)"
    }

    var formattedDuration: String? {
        guard isVideo else { return nil }
        return CleanupFormatters.formatDuration(duration)
    }
}
