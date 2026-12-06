import AVFoundation
import Foundation
import Observation
@preconcurrency import Photos
import PhotosUI
import SwiftData
import UIKit

extension Notification.Name {
    static let swipeCleanAssetsDeleted = Notification.Name("SwipeCleanAssetsDeletedNotification")
}

private final class PhotoLibraryObserverProxy: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onChange()
    }
}

/// Manages PhotoKit authorization, library indexing, PHCachingImageManager prefetching,
/// Safe List synchronization with SwiftData, and single-call batch deletion.
@MainActor
@Observable
final class PhotoLibraryManager {
    // MARK: - Observable State
    var authorizationStatus: PHAuthorizationStatus
    var isLoadingLibrary: Bool = false
    var isSortingVideos: Bool = false
    var videoSortProgress: Double = 0
    var videoSortOrder: VideoSortOrder = .largestFirst

    private(set) var allMediaAssets: [PHAsset] = []
    private(set) var photoAssets: [PHAsset] = []
    private(set) var videoAssets: [PHAsset] = []
    private(set) var screenshotAssets: [PHAsset] = []
    private(set) var monthGroups: [MonthGroupSummary] = []

    private(set) var safeAssetIdentifiers: Set<String> = []
    private(set) var trashQueue: [PHAsset] = []
    private(set) var trashQueueTotalBytes: Int64 = 0
    var isDeletingBatch: Bool = false
    var lastBatchError: String?

    // MARK: - Internal Caches & Dependencies
    @ObservationIgnored let sizeCache = AssetSizeCache()
    @ObservationIgnored private let cachingManager = PHCachingImageManager()
    @ObservationIgnored private let cardTargetPixelSize: CGSize

    @ObservationIgnored private var rawLibraryAssets: [PHAsset] = []
    @ObservationIgnored private var monthAssetsMap: [String: [PHAsset]] = [:]
    @ObservationIgnored private var trashQueueIDs: Set<String> = []
    @ObservationIgnored private var cachedAssetMap: [String: PHAsset] = [:]
    @ObservationIgnored private var observerProxy: PhotoLibraryObserverProxy?
    @ObservationIgnored private var isRegisteredObserver: Bool = false
    @ObservationIgnored private var modelContext: ModelContext?
    @ObservationIgnored private var needsCategoryRebuild: Bool = false
    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    var hasLibraryAccess: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    var trashQueueCount: Int {
        trashQueue.count
    }

    var formattedTrashQueueSize: String {
        CleanupFormatters.formatBytes(trashQueueTotalBytes)
    }

    init() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        self.authorizationStatus = status

        let screenBounds = UIScreen.main.bounds
        let scale = UIScreen.main.scale
        self.cardTargetPixelSize = CGSize(
            width: min(max(screenBounds.width * scale, 900), 1600),
            height: min(max(screenBounds.height * scale, 1200), 2200)
        )

        self.cachingManager.allowsCachingHighQualityImages = true

        if status == .authorized || status == .limited {
            registerObserverIfNeeded()
        }
    }

    deinit {
        if let observerProxy, isRegisteredObserver {
            PHPhotoLibrary.shared().unregisterChangeObserver(observerProxy)
        }
    }

    // MARK: - SwiftData Configuration & Sync

    func configure(modelContext: ModelContext) {
        self.modelContext = modelContext
        syncSafeIdentifiersFromStore()
        if hasLibraryAccess {
            loadLibraryIfNeeded()
        }
    }

    func syncSafeIdentifiersFromStore() {
        guard let modelContext else { return }
        let descriptor = FetchDescriptor<SafeAssetRecord>()
        if let records = try? modelContext.fetch(descriptor) {
            safeAssetIdentifiers = Set(records.map(\.localIdentifier))
        }
    }

    // MARK: - Authorization

    func refreshAuthorizationStatus() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let previous = authorizationStatus
        authorizationStatus = current

        if current == .authorized || current == .limited {
            registerObserverIfNeeded()
            if previous != current || rawLibraryAssets.isEmpty {
                Task {
                    await reloadLibrary()
                }
            }
        }
    }

    func requestAuthorization() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        if status == .authorized || status == .limited {
            registerObserverIfNeeded()
            await reloadLibrary()
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func presentLimitedLibraryPicker() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? windowScene.windows.first?.rootViewController,
              let topVC = Self.topViewController(from: rootVC)
        else {
            return
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: topVC)
    }

    private static func topViewController(from root: UIViewController?) -> UIViewController? {
        guard let root else { return nil }
        if let presented = root.presentedViewController {
            return topViewController(from: presented)
        }
        if let nav = root as? UINavigationController {
            return topViewController(from: nav.visibleViewController)
        }
        if let tab = root as? UITabBarController {
            return topViewController(from: tab.selectedViewController)
        }
        return root
    }

    private func registerObserverIfNeeded() {
        guard !isRegisteredObserver else { return }
        let proxy = PhotoLibraryObserverProxy { [weak self] in
            Task { @MainActor [weak self] in
                await self?.reloadLibrary()
            }
        }
        observerProxy = proxy
        PHPhotoLibrary.shared().register(proxy)
        isRegisteredObserver = true
    }

    // MARK: - Library Loading & Filtering

    func loadLibraryIfNeeded() {
        guard hasLibraryAccess else { return }
        if rawLibraryAssets.isEmpty && !isLoadingLibrary {
            Task {
                await reloadLibrary()
            }
        }
    }

    func reloadLibrary() async {
        guard hasLibraryAccess else { return }
        reloadTask?.cancel()

        let task = Task {
            isLoadingLibrary = true
            defer { isLoadingLibrary = false }

            let fetchedRaw = await Task.detached(priority: .userInitiated) { () -> [PHAsset] in
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                options.includeHiddenAssets = false
                options.predicate = NSPredicate(
                    format: "mediaType == %d || mediaType == %d",
                    PHAssetMediaType.image.rawValue,
                    PHAssetMediaType.video.rawValue
                )
                let result = PHAsset.fetchAssets(with: options)
                var assets: [PHAsset] = []
                assets.reserveCapacity(result.count)
                result.enumerateObjects { asset, _, _ in
                    assets.append(asset)
                }
                return assets
            }.value

            if Task.isCancelled { return }

            let previousIDs = Set(rawLibraryAssets.map(\.localIdentifier))
            rawLibraryAssets = fetchedRaw

            // Prune any trashed assets that no longer exist in Photos
            let liveIDs = Set(fetchedRaw.map(\.localIdentifier))
            let externallyRemovedIDs = previousIDs.subtracting(liveIDs)
            if !externallyRemovedIDs.isEmpty {
                NotificationCenter.default.post(
                    name: .swipeCleanAssetsDeleted,
                    object: nil,
                    userInfo: ["deletedIDs": externallyRemovedIDs]
                )
            }

            let prunedTrash = trashQueue.filter { liveIDs.contains($0.localIdentifier) }
            if prunedTrash.count != trashQueue.count {
                trashQueue = prunedTrash
                trashQueueIDs = Set(prunedTrash.map(\.localIdentifier))
                await recalculateTrashQueueBytes()
            }

            await rebuildFilteredCategories()
        }

        reloadTask = task
        await task.value
    }

    func rebuildCategoriesIfNeeded() {
        guard needsCategoryRebuild else { return }
        Task {
            await rebuildFilteredCategories()
        }
    }

    func rebuildFilteredCategories() async {
        needsCategoryRebuild = false
        syncSafeIdentifiersFromStore()

        let raw = rawLibraryAssets
        let excludedIDs = safeAssetIdentifiers.union(trashQueueIDs)

        let categorized = await Task.detached(priority: .userInitiated) { () -> (
            all: [PHAsset],
            photos: [PHAsset],
            videos: [PHAsset],
            screenshots: [PHAsset],
            monthGroups: [MonthGroupSummary],
            monthMap: [String: [PHAsset]]
        ) in
            let calendar = Calendar.current
            var all: [PHAsset] = []
            var photos: [PHAsset] = []
            var videos: [PHAsset] = []
            var screenshots: [PHAsset] = []
            var bucketAssets: [MonthBucket: [PHAsset]] = [:]

            all.reserveCapacity(raw.count)

            for asset in raw {
                if Task.isCancelled { break }
                if excludedIDs.contains(asset.localIdentifier) { continue }

                all.append(asset)

                if asset.mediaType == .video {
                    videos.append(asset)
                } else if asset.mediaType == .image {
                    photos.append(asset)
                    if asset.mediaSubtypes.contains(.photoScreenshot) {
                        screenshots.append(asset)
                    }
                }

                let bucket: MonthBucket
                if let creationDate = asset.creationDate {
                    let comps = calendar.dateComponents([.year, .month], from: creationDate)
                    bucket = MonthBucket(year: comps.year ?? 0, month: comps.month ?? 0)
                } else {
                    bucket = MonthBucket(year: 0, month: 0)
                }
                bucketAssets[bucket, default: []].append(asset)
            }

            let sortedBuckets = bucketAssets.keys.sorted { lhs, rhs in
                if lhs.year != rhs.year { return lhs.year > rhs.year }
                return lhs.month > rhs.month
            }

            var summaries: [MonthGroupSummary] = []
            var monthMap: [String: [PHAsset]] = [:]
            summaries.reserveCapacity(sortedBuckets.count)

            for bucket in sortedBuckets {
                let items = bucketAssets[bucket] ?? []
                monthMap[bucket.id] = items
                summaries.append(
                    MonthGroupSummary(
                        bucket: bucket,
                        assetCount: items.count,
                        representativeAsset: items.first
                    )
                )
            }

            return (all, photos, videos, screenshots, summaries, monthMap)
        }.value

        if Task.isCancelled { return }

        allMediaAssets = categorized.all
        photoAssets = categorized.photos
        videoAssets = categorized.videos
        screenshotAssets = categorized.screenshots
        monthGroups = categorized.monthGroups
        monthAssetsMap = categorized.monthMap
    }

    func count(for category: CleanupCategory) -> Int {
        switch category {
        case .allMedia:
            return allMediaAssets.count
        case .photosOnly:
            return photoAssets.count
        case .videosOnly:
            return videoAssets.count
        case .screenshots:
            return screenshotAssets.count
        case .month(let bucket):
            return monthAssetsMap[bucket.id]?.count ?? 0
        }
    }

    func assets(for category: CleanupCategory, videoSortOrder: VideoSortOrder? = nil) async -> [PHAsset] {
        switch category {
        case .allMedia:
            return allMediaAssets
        case .photosOnly:
            return photoAssets
        case .videosOnly:
            let order = videoSortOrder ?? self.videoSortOrder
            return await sortedVideos(order: order)
        case .screenshots:
            return screenshotAssets
        case .month(let bucket):
            return monthAssetsMap[bucket.id] ?? []
        }
    }

    func sortedVideos(order: VideoSortOrder) async -> [PHAsset] {
        let baseVideos = videoAssets
        guard order == .largestFirst, !baseVideos.isEmpty else {
            return baseVideos
        }

        isSortingVideos = true
        videoSortProgress = 0
        defer {
            isSortingVideos = false
            videoSortProgress = 1
        }

        let sizes = await sizeCache.resolveSizes(for: baseVideos) { [weak self] done, total in
            guard total > 0 else { return }
            let progress = Double(done) / Double(total)
            Task { @MainActor [weak self] in
                self?.videoSortProgress = progress
            }
        }

        return baseVideos.sorted { lhs, rhs in
            let leftSize = sizes[lhs.localIdentifier] ?? 0
            let rightSize = sizes[rhs.localIdentifier] ?? 0
            if leftSize != rightSize {
                return leftSize > rightSize
            }
            let leftDate = lhs.creationDate ?? .distantPast
            let rightDate = rhs.creationDate ?? .distantPast
            return leftDate > rightDate
        }
    }

    // MARK: - Safe List (Always Keep)

    func markAsSafe(_ asset: PHAsset) {
        let identifier = asset.localIdentifier
        safeAssetIdentifiers.insert(identifier)
        needsCategoryRebuild = true

        if let modelContext {
            let descriptor = FetchDescriptor<SafeAssetRecord>(
                predicate: #Predicate { $0.localIdentifier == identifier }
            )
            let existing = (try? modelContext.fetch(descriptor)) ?? []
            if existing.isEmpty {
                let cachedBytes = sizeCache.cachedSize(for: identifier) ?? 0
                let record = SafeAssetRecord(
                    localIdentifier: identifier,
                    dateAdded: Date(),
                    creationDate: asset.creationDate,
                    mediaTypeRaw: asset.mediaType.rawValue,
                    byteSize: cachedBytes
                )
                modelContext.insert(record)
                try? modelContext.save()

                if cachedBytes == 0 {
                    Task { [weak self] in
                        let resolved = await self?.sizeCache.byteSize(for: asset) ?? 0
                        guard let self,
                              self.safeAssetIdentifiers.contains(identifier),
                              !record.isDeleted,
                              record.modelContext != nil else {
                            return
                        }
                        record.byteSize = resolved
                        try? self.modelContext?.save()
                    }
                }
            }
        }
    }

    func unmarkAsSafe(localIdentifier: String) {
        safeAssetIdentifiers.remove(localIdentifier)
        needsCategoryRebuild = true

        if let modelContext {
            let descriptor = FetchDescriptor<SafeAssetRecord>(
                predicate: #Predicate { $0.localIdentifier == localIdentifier }
            )
            if let existing = try? modelContext.fetch(descriptor) {
                for record in existing {
                    modelContext.delete(record)
                }
                try? modelContext.save()
            }
        }

        Task {
            await rebuildFilteredCategories()
        }
    }

    func unmarkAllSafe() {
        safeAssetIdentifiers.removeAll()
        needsCategoryRebuild = true

        if let modelContext {
            let descriptor = FetchDescriptor<SafeAssetRecord>()
            if let records = try? modelContext.fetch(descriptor) {
                for record in records {
                    modelContext.delete(record)
                }
                try? modelContext.save()
            }
        }

        Task {
            await rebuildFilteredCategories()
        }
    }

    func fetchAssets(forLocalIdentifiers identifiers: [String]) -> [String: PHAsset] {
        guard !identifiers.isEmpty else { return [:] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var map: [String: PHAsset] = [:]
        map.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            map[asset.localIdentifier] = asset
        }
        return map
    }

    // MARK: - Trash Queue & Single-Batch Deletion

    func isQueuedForTrash(_ asset: PHAsset) -> Bool {
        trashQueueIDs.contains(asset.localIdentifier)
    }

    func enqueueForTrash(_ asset: PHAsset) {
        let identifier = asset.localIdentifier
        guard !trashQueueIDs.contains(identifier) else { return }

        trashQueueIDs.insert(identifier)
        trashQueue.append(asset)
        needsCategoryRebuild = true

        if let cached = sizeCache.cachedSize(for: identifier) {
            trashQueueTotalBytes += cached
        } else {
            Task {
                let bytes = await sizeCache.byteSize(for: asset)
                if trashQueueIDs.contains(identifier) {
                    await recalculateTrashQueueBytes()
                } else {
                    _ = bytes
                }
            }
        }
    }

    func removeFromTrash(_ asset: PHAsset) {
        let identifier = asset.localIdentifier
        guard trashQueueIDs.remove(identifier) != nil else { return }
        trashQueue.removeAll { $0.localIdentifier == identifier }
        needsCategoryRebuild = true

        if let cached = sizeCache.cachedSize(for: identifier) {
            trashQueueTotalBytes = max(0, trashQueueTotalBytes - cached)
        } else {
            Task {
                await recalculateTrashQueueBytes()
            }
        }
    }

    func removeFromTrash(identifiers: Set<String>) {
        guard !identifiers.isEmpty else { return }
        trashQueueIDs.subtract(identifiers)
        trashQueue.removeAll { identifiers.contains($0.localIdentifier) }
        needsCategoryRebuild = true

        Task {
            await recalculateTrashQueueBytes()
            await rebuildFilteredCategories()
        }
    }

    func clearTrashQueue() {
        trashQueue.removeAll()
        trashQueueIDs.removeAll()
        trashQueueTotalBytes = 0
        needsCategoryRebuild = true
        Task {
            await rebuildFilteredCategories()
        }
    }

    func recalculateTrashQueueBytes() async {
        let currentQueue = trashQueue
        let total = await sizeCache.totalCachedOrComputedSize(for: currentQueue)
        if trashQueue.count == currentQueue.count {
            trashQueueTotalBytes = total
        }
    }

    /// Executes a single PhotoKit `performChanges` batch delete for the specified assets
    /// (or all queued assets if omitted), keeping the queue intact if the user cancels.
    func executeBatchDelete(
        selectedAssets: [PHAsset]? = nil,
        restoredAssetIDs: Set<String> = [],
        categoryTitle: String = "Dọn dẹp thư viện"
    ) async -> BatchDeleteOutcome {
        let assetsToDelete = selectedAssets ?? trashQueue
        guard !assetsToDelete.isEmpty, !isDeletingBatch else {
            return .cancelled
        }

        isDeletingBatch = true
        lastBatchError = nil
        defer { isDeletingBatch = false }

        // Resolve exact bytes BEFORE deleting from PhotoKit so PHAssetResource queries succeed.
        let freedBytes = await sizeCache.totalCachedOrComputedSize(for: assetsToDelete)
        let deletedIDs = Set(assetsToDelete.map(\.localIdentifier))

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assetsToDelete as NSArray)
            }

            if let modelContext {
                let record = CleanupSessionRecord(
                    deletedAt: Date(),
                    deletedCount: assetsToDelete.count,
                    freedBytes: freedBytes,
                    categoryTitle: categoryTitle
                )
                modelContext.insert(record)
                try? modelContext.save()
            }

            let idsToRemoveFromQueue = deletedIDs.union(restoredAssetIDs)
            trashQueueIDs.subtract(idsToRemoveFromQueue)
            trashQueue.removeAll { idsToRemoveFromQueue.contains($0.localIdentifier) }
            await recalculateTrashQueueBytes()

            rawLibraryAssets.removeAll { deletedIDs.contains($0.localIdentifier) }
            needsCategoryRebuild = true
            await rebuildFilteredCategories()

            NotificationCenter.default.post(
                name: .swipeCleanAssetsDeleted,
                object: nil,
                userInfo: ["deletedIDs": deletedIDs]
            )

            HapticManager.shared.batchDeleteSuccess()
            return .success(count: assetsToDelete.count, freedBytes: freedBytes, deletedIDs: deletedIDs)
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return .cancelled
        } catch {
            let nsError = error as NSError
            if nsError.domain == PHPhotosErrorDomain && nsError.code == PHPhotosError.userCancelled.rawValue {
                return .cancelled
            }
            let message = "Không thể xóa ảnh/video: \(error.localizedDescription)"
            lastBatchError = message
            HapticManager.shared.error()
            return .failure(message)
        }
    }

    // MARK: - PHCachingImageManager Prefetching & Media Requests

    private static func makeCardImageOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return options
    }

    func updatePrefetchWindow(for assets: [PHAsset], currentIndex: Int) {
        guard !assets.isEmpty else {
            stopAllPrefetching()
            return
        }

        let start = max(0, currentIndex - 1)
        let end = min(assets.count, currentIndex + 6)
        guard start < end else { return }

        let desiredAssets = Array(assets[start..<end])
        let desiredIDs = Set(desiredAssets.map(\.localIdentifier))

        let assetsToStop = cachedAssetMap.compactMap { key, asset in
            desiredIDs.contains(key) ? nil : asset
        }
        let assetsToStart = desiredAssets.filter { asset in
            cachedAssetMap[asset.localIdentifier] == nil
        }

        let options = Self.makeCardImageOptions()

        if !assetsToStop.isEmpty {
            cachingManager.stopCachingImages(
                for: assetsToStop,
                targetSize: cardTargetPixelSize,
                contentMode: .aspectFit,
                options: options
            )
            for asset in assetsToStop {
                cachedAssetMap.removeValue(forKey: asset.localIdentifier)
            }
        }

        if !assetsToStart.isEmpty {
            cachingManager.startCachingImages(
                for: assetsToStart,
                targetSize: cardTargetPixelSize,
                contentMode: .aspectFit,
                options: options
            )
            for asset in assetsToStart {
                cachedAssetMap[asset.localIdentifier] = asset
            }
        }
    }

    func stopAllPrefetching() {
        cachingManager.stopCachingImagesForAllAssets()
        cachedAssetMap.removeAll()
    }

    @discardableResult
    func requestCardImage(
        for asset: PHAsset,
        completion: @escaping @MainActor (UIImage?, Bool) -> Void
    ) -> PHImageRequestID {
        let options = Self.makeCardImageOptions()
        return cachingManager.requestImage(
            for: asset,
            targetSize: cardTargetPixelSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if isCancelled { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            Task { @MainActor in
                completion(image, isDegraded)
            }
        }
    }

    @discardableResult
    func requestFullResolutionImage(
        for asset: PHAsset,
        completion: @escaping @MainActor (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .none
        options.isNetworkAccessAllowed = true

        return PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if isCancelled { return }
            Task { @MainActor in
                completion(image)
            }
        }
    }

    @discardableResult
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        completion: @escaping @MainActor (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        return cachingManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if isCancelled { return }
            Task { @MainActor in
                completion(image)
            }
        }
    }

    @discardableResult
    func requestLivePhoto(
        for asset: PHAsset,
        completion: @escaping @MainActor (PHLivePhoto?, Bool) -> Void
    ) -> PHImageRequestID {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true

        return PHImageManager.default().requestLivePhoto(
            for: asset,
            targetSize: cardTargetPixelSize,
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if isCancelled { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            Task { @MainActor in
                completion(livePhoto, isDegraded)
            }
        }
    }

    @discardableResult
    func requestVideoPlayerItem(
        for asset: PHAsset,
        completion: @escaping @MainActor (AVPlayerItem?) -> Void
    ) -> PHImageRequestID {
        let options = PHVideoRequestOptions()
        options.deliveryMode = .automatic
        options.isNetworkAccessAllowed = true

        return PHImageManager.default().requestPlayerItem(
            forVideo: asset,
            options: options
        ) { playerItem, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if isCancelled { return }
            Task { @MainActor in
                completion(playerItem)
            }
        }
    }

    func cancelImageRequest(_ requestID: PHImageRequestID) {
        guard requestID != PHInvalidImageRequestID else { return }
        cachingManager.cancelImageRequest(requestID)
    }

    func cancelLiveOrVideoRequest(_ requestID: PHImageRequestID) {
        guard requestID != PHInvalidImageRequestID else { return }
        PHImageManager.default().cancelImageRequest(requestID)
    }
}
