import AVFoundation
import Foundation
import Observation
@preconcurrency import Photos

struct ProgrammaticSwipeRequest: Equatable {
    let id = UUID()
    let assetID: String
    let decision: SwipeDecision
}

/// Manages the Tinder-style card stack state, undo history, prefetch window,
/// audio mute settings, and synchronization with Trash Queue & Safe List.
@MainActor
@Observable
final class CardStackViewModel {
    let category: CleanupCategory
    let photoManager: PhotoLibraryManager

    private(set) var deckAssets: [PHAsset] = []
    private(set) var currentIndex: Int = 0
    private(set) var undoStack: [SwipeHistoryEntry] = []

    private(set) var keptCount: Int = 0
    private(set) var queuedTrashCount: Int = 0
    private(set) var markedSafeCount: Int = 0

    var isMuted: Bool
    var showMetadataOverlay: Bool = true
    var isTopCardZoomed: Bool = false
    var videoSortOrder: VideoSortOrder
    var isLoadingDeck: Bool = false
    var isAnimatingExit: Bool = false
    var pendingProgrammaticSwipe: ProgrammaticSwipeRequest?
    var showingTrashReview: Bool = false
    var completionBannerMessage: String?

    @ObservationIgnored private var deletionObserver: NSObjectProtocol?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?

    init(category: CleanupCategory, photoManager: PhotoLibraryManager) {
        self.category = category
        self.photoManager = photoManager
        self.videoSortOrder = photoManager.videoSortOrder

        if UserDefaults.standard.object(forKey: "defaultVideoMuted") == nil {
            self.isMuted = true
        } else {
            self.isMuted = UserDefaults.standard.bool(forKey: "defaultVideoMuted")
        }

        self.deletionObserver = NotificationCenter.default.addObserver(
            forName: .swipeCleanAssetsDeleted,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let deletedIDs = notification.userInfo?["deletedIDs"] as? Set<String> ?? []
            Task { @MainActor [weak self] in
                self?.handleDeletedAssets(deletedIDs)
            }
        }

        configureAudioSession()
    }

    deinit {
        if let deletionObserver {
            NotificationCenter.default.removeObserver(deletionObserver)
        }
    }

    // MARK: - Computed Properties

    var topAsset: PHAsset? {
        guard currentIndex >= 0, currentIndex < deckAssets.count else { return nil }
        return deckAssets[currentIndex]
    }

    var visibleCards: [PHAsset] {
        guard currentIndex < deckAssets.count else { return [] }
        let upperBound = min(deckAssets.count, currentIndex + 3)
        return Array(deckAssets[currentIndex..<upperBound])
    }

    var isFinished: Bool {
        !isLoadingDeck && currentIndex >= deckAssets.count
    }

    var canUndo: Bool {
        !undoStack.isEmpty && !isAnimatingExit
    }

    var totalAssetsCount: Int {
        deckAssets.count
    }

    var remainingCount: Int {
        max(0, deckAssets.count - currentIndex)
    }

    var reviewedCount: Int {
        min(currentIndex, deckAssets.count)
    }

    var progressFraction: Double {
        guard !deckAssets.isEmpty else { return 0 }
        return Double(reviewedCount) / Double(deckAssets.count)
    }

    var isVideoCategory: Bool {
        if case .videosOnly = category {
            return true
        }
        return false
    }

    // MARK: - Loading & Sorting

    func loadDeck() async {
        isLoadingDeck = true
        defer { isLoadingDeck = false }

        HapticManager.shared.prepareForSwipe()

        let fetched = await photoManager.assets(for: category, videoSortOrder: videoSortOrder)
        let filtered = fetched.filter { asset in
            !photoManager.safeAssetIdentifiers.contains(asset.localIdentifier) &&
            !photoManager.isQueuedForTrash(asset)
        }

        deckAssets = filtered
        currentIndex = 0
        isTopCardZoomed = false
        undoStack.removeAll()
        keptCount = 0
        queuedTrashCount = 0
        markedSafeCount = 0

        updatePrefetchWindow()
    }

    func switchVideoSortOrder(to newOrder: VideoSortOrder) async {
        guard isVideoCategory, videoSortOrder != newOrder else { return }
        videoSortOrder = newOrder
        photoManager.videoSortOrder = newOrder
        HapticManager.shared.tap()
        await loadDeck()
    }

    // MARK: - Swipe Actions

    func commitSwipe(_ decision: SwipeDecision, for asset: PHAsset) {
        guard let currentTop = topAsset, currentTop.localIdentifier == asset.localIdentifier else {
            isAnimatingExit = false
            pendingProgrammaticSwipe = nil
            return
        }

        let entry = SwipeHistoryEntry(index: currentIndex, asset: asset, decision: decision)
        undoStack.append(entry)

        switch decision {
        case .keep:
            keptCount += 1
        case .trash:
            queuedTrashCount += 1
            photoManager.enqueueForTrash(asset)
        case .markSafe:
            markedSafeCount += 1
            photoManager.markAsSafe(asset)
        }

        currentIndex += 1
        isTopCardZoomed = false
        isAnimatingExit = false
        pendingProgrammaticSwipe = nil
        updatePrefetchWindow()
    }

    func triggerButtonSwipe(_ decision: SwipeDecision) {
        guard !isAnimatingExit, !isTopCardZoomed, let asset = topAsset else { return }
        isAnimatingExit = true
        HapticManager.shared.swipeCommitted(for: decision)
        pendingProgrammaticSwipe = ProgrammaticSwipeRequest(
            assetID: asset.localIdentifier,
            decision: decision
        )
    }

    func undoLastSwipe() {
        guard !isAnimatingExit, let last = undoStack.popLast() else { return }

        switch last.decision {
        case .keep:
            keptCount = max(0, keptCount - 1)
        case .trash:
            queuedTrashCount = max(0, queuedTrashCount - 1)
            photoManager.removeFromTrash(last.asset)
        case .markSafe:
            markedSafeCount = max(0, markedSafeCount - 1)
            photoManager.unmarkAsSafe(localIdentifier: last.asset.localIdentifier)
        }

        currentIndex = max(0, min(last.index, deckAssets.count))
        isTopCardZoomed = false
        HapticManager.shared.undo()
        updatePrefetchWindow()
    }

    func handleDeletedAssets(_ deletedIDs: Set<String>) {
        guard !deletedIDs.isEmpty else { return }

        var newDeck: [PHAsset] = []
        newDeck.reserveCapacity(deckAssets.count)
        var oldToNewIndex: [Int: Int] = [:]
        var removedBeforeCurrent = 0

        for (oldIndex, asset) in deckAssets.enumerated() {
            if deletedIDs.contains(asset.localIdentifier) {
                if oldIndex < currentIndex {
                    removedBeforeCurrent += 1
                }
            } else {
                oldToNewIndex[oldIndex] = newDeck.count
                newDeck.append(asset)
            }
        }

        deckAssets = newDeck
        currentIndex = max(0, min(currentIndex - removedBeforeCurrent, newDeck.count))
        isTopCardZoomed = false

        undoStack = undoStack.compactMap { entry in
            guard !deletedIDs.contains(entry.asset.localIdentifier),
                  let mappedIndex = oldToNewIndex[entry.index] else {
                return nil
            }
            return SwipeHistoryEntry(index: mappedIndex, asset: entry.asset, decision: entry.decision)
        }

        updatePrefetchWindow()
    }

    // MARK: - Media & Audio Controls

    func toggleMute() {
        isMuted.toggle()
        HapticManager.shared.tap()
        configureAudioSession()
    }

    func toggleMetadataOverlay() {
        showMetadataOverlay.toggle()
        HapticManager.shared.tap()
    }

    func showSuccessBanner(count: Int, freedBytes: Int64) {
        bannerTask?.cancel()
        let formattedSize = CleanupFormatters.formatBytes(freedBytes)
        completionBannerMessage = "Đã xóa \(count) mục · Giải phóng \(formattedSize)"

        bannerTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled {
                completionBannerMessage = nil
            }
        }
    }

    func cleanupOnDisappear() {
        photoManager.stopAllPrefetching()
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .moviePlayback)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        if isMuted {
            try? session.setCategory(.ambient, mode: .moviePlayback)
        } else {
            try? session.setCategory(.playback, mode: .moviePlayback)
            try? session.setActive(true)
        }
    }

    private func updatePrefetchWindow() {
        photoManager.updatePrefetchWindow(for: deckAssets, currentIndex: currentIndex)
    }
}
