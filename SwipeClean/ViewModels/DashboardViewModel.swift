import Foundation
import Observation

/// Coordinates dashboard filtering, video sort preferences, and transient cleanup feedback banners.
@MainActor
@Observable
final class DashboardViewModel {
    var selectedVideoSortOrder: VideoSortOrder = .largestFirst
    var monthSearchText: String = ""
    var showingSettings: Bool = false
    var showingTrashReview: Bool = false
    var batchBannerMessage: String?

    @ObservationIgnored private var bannerDismissTask: Task<Void, Never>?

    func syncSortOrder(from photoManager: PhotoLibraryManager) {
        selectedVideoSortOrder = photoManager.videoSortOrder
    }

    func toggleVideoSortOrder(on photoManager: PhotoLibraryManager) {
        let nextOrder: VideoSortOrder = (selectedVideoSortOrder == .largestFirst) ? .newestFirst : .largestFirst
        selectedVideoSortOrder = nextOrder
        photoManager.videoSortOrder = nextOrder
        HapticManager.shared.tap()
    }

    func filteredMonthGroups(from groups: [MonthGroupSummary]) -> [MonthGroupSummary] {
        let query = monthSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return groups }
        return groups.filter { summary in
            summary.bucket.title.lowercased().contains(query)
        }
    }

    func totalFreedBytes(from sessions: [CleanupSessionRecord]) -> Int64 {
        sessions.reduce(0) { $0 + $1.freedBytes }
    }

    func totalDeletedCount(from sessions: [CleanupSessionRecord]) -> Int {
        sessions.reduce(0) { $0 + $1.deletedCount }
    }

    func showDeleteSuccessBanner(count: Int, freedBytes: Int64) {
        bannerDismissTask?.cancel()
        let formattedSize = CleanupFormatters.formatBytes(freedBytes)
        batchBannerMessage = "Đã xóa \(count) mục · Giải phóng \(formattedSize)"

        bannerDismissTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled {
                batchBannerMessage = nil
            }
        }
    }
}
