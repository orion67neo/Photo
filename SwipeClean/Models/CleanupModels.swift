import Foundation
@preconcurrency import Photos
import SwiftUI

struct MonthBucket: Identifiable, Hashable, Sendable {
    let year: Int
    let month: Int

    var id: String {
        "\(year)-\(String(format: "%02d", month))"
    }

    var title: String {
        if year == 0 || month == 0 {
            return "Không rõ thời gian"
        }
        return "Tháng \(month)/\(year)"
    }
}

struct MonthGroupSummary: Identifiable, Hashable, @unchecked Sendable {
    let bucket: MonthBucket
    let assetCount: Int
    let representativeAsset: PHAsset?

    var id: String { bucket.id }

    static func == (lhs: MonthGroupSummary, rhs: MonthGroupSummary) -> Bool {
        lhs.bucket == rhs.bucket &&
        lhs.assetCount == rhs.assetCount &&
        lhs.representativeAsset?.localIdentifier == rhs.representativeAsset?.localIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bucket)
        hasher.combine(assetCount)
        hasher.combine(representativeAsset?.localIdentifier)
    }
}

enum VideoSortOrder: String, CaseIterable, Identifiable, Sendable {
    case largestFirst
    case newestFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .largestFirst:
            return "Nặng nhất trước"
        case .newestFirst:
            return "Mới nhất trước"
        }
    }

    var shortLabel: String {
        switch self {
        case .largestFirst:
            return "Nặng nhất"
        case .newestFirst:
            return "Mới nhất"
        }
    }

    var systemImage: String {
        switch self {
        case .largestFirst:
            return "arrow.down.circle.fill"
        case .newestFirst:
            return "clock.fill"
        }
    }
}

enum CleanupCategory: Hashable, Identifiable {
    case allMedia
    case photosOnly
    case videosOnly
    case screenshots
    case month(MonthBucket)

    var id: String {
        switch self {
        case .allMedia:
            return "allMedia"
        case .photosOnly:
            return "photosOnly"
        case .videosOnly:
            return "videosOnly"
        case .screenshots:
            return "screenshots"
        case .month(let bucket):
            return "month_\(bucket.id)"
        }
    }

    var title: String {
        switch self {
        case .allMedia:
            return "Tất cả bộ sưu tập"
        case .photosOnly:
            return "Chỉ Ảnh"
        case .videosOnly:
            return "Chỉ Video"
        case .screenshots:
            return "Ảnh chụp màn hình"
        case .month(let bucket):
            return bucket.title
        }
    }

    var subtitle: String {
        switch self {
        case .allMedia:
            return "Toàn bộ ảnh & video chưa giữ cố định"
        case .photosOnly:
            return "Ảnh tĩnh và Live Photo"
        case .videosOnly:
            return "Giải phóng dung lượng nhanh"
        case .screenshots:
            return "Ảnh chụp màn hình thường xóa"
        case .month:
            return "Dọn dẹp gọn theo từng tháng"
        }
    }

    var systemImage: String {
        switch self {
        case .allMedia:
            return "photo.stack.fill"
        case .photosOnly:
            return "photo.fill.on.rectangle.fill"
        case .videosOnly:
            return "video.fill"
        case .screenshots:
            return "camera.viewfinder"
        case .month:
            return "calendar"
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .allMedia:
            return [Color(red: 0.28, green: 0.42, blue: 0.98), Color(red: 0.44, green: 0.27, blue: 0.94)]
        case .photosOnly:
            return [Color(red: 0.06, green: 0.68, blue: 0.54), Color(red: 0.05, green: 0.52, blue: 0.72)]
        case .videosOnly:
            return [Color(red: 0.96, green: 0.39, blue: 0.22), Color(red: 0.88, green: 0.19, blue: 0.42)]
        case .screenshots:
            return [Color(red: 0.56, green: 0.31, blue: 0.95), Color(red: 0.76, green: 0.24, blue: 0.83)]
        case .month:
            return [Color(red: 0.22, green: 0.55, blue: 0.96), Color(red: 0.15, green: 0.38, blue: 0.85)]
        }
    }
}

enum SwipeDecision: Equatable, Sendable {
    case keep
    case trash
    case markSafe

    var stampTitle: String {
        switch self {
        case .keep:
            return "GIỮ LẠI"
        case .trash:
            return "XÓA"
        case .markSafe:
            return "LUÔN GIỮ"
        }
    }

    var stampColor: Color {
        switch self {
        case .keep:
            return Color(red: 0.13, green: 0.80, blue: 0.42)
        case .trash:
            return Color(red: 0.96, green: 0.26, blue: 0.29)
        case .markSafe:
            return Color(red: 0.99, green: 0.72, blue: 0.16)
        }
    }

    var stampIcon: String {
        switch self {
        case .keep:
            return "checkmark.circle.fill"
        case .trash:
            return "trash.fill"
        case .markSafe:
            return "checkmark.shield.fill"
        }
    }
}

struct SwipeHistoryEntry: Identifiable {
    let id = UUID()
    let index: Int
    let asset: PHAsset
    let decision: SwipeDecision
}

enum BatchDeleteOutcome: Equatable {
    case success(count: Int, freedBytes: Int64, deletedIDs: Set<String>)
    case cancelled
    case failure(String)
}
