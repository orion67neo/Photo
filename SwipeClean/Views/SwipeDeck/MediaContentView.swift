import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Renders Photo, Live Photo (`PHLivePhotoView`), or Video (`AVPlayer`) inside a swipe card,
/// backed by instant `PHCachingImageManager` previews and async real file size resolution.
struct MediaContentView: View {
    let asset: PHAsset
    let isActive: Bool
    let isMuted: Bool
    let showMetadataOverlay: Bool
    @Binding var isZoomed: Bool
    let onToggleMute: () -> Void

    @Environment(PhotoLibraryManager.self) private var photoManager

    @State private var previewImage: UIImage?
    @State private var imageRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var fullResRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var hasRequestedFullRes: Bool = false
    @State private var hasLoadedFullRes: Bool = false

    @State private var livePhoto: PHLivePhoto?
    @State private var livePhotoRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var isLivePhotoPlaying: Bool = false
    @State private var livePlaybackTrigger: Int = 0

    @State private var videoController = CardVideoPlayerController()
    @State private var resolvedByteSize: Int64?

    @State private var currentScale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    private let minZoomScale: CGFloat = 1.0
    private let maxZoomScale: CGFloat = 5.0
    private let doubleTapZoomScale: CGFloat = 2.5

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.06)

                zoomableMediaLayer(in: geometry.size)

                // Top badges, mute toggle & metadata overlay (auto-fade out when zoomed)
                VStack {
                    HStack(alignment: .center, spacing: 8) {
                        mediaTypeBadge

                        Spacer()

                        if asset.isVideo || asset.isLivePhoto {
                            Button {
                                onToggleMute()
                            } label: {
                                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(.black.opacity(0.55), in: Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.white.opacity(0.2), lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isMuted ? "Bật tiếng" : "Tắt tiếng")
                        }
                    }
                    .padding(14)
                    .opacity(isZoomed ? 0 : 1)
                    .allowsHitTesting(!isZoomed)

                    Spacer()

                    if asset.isVideo && isActive {
                        videoProgressBar
                            .padding(.horizontal, 16)
                            .padding(.bottom, showMetadataOverlay ? 0 : 12)
                    }

                    if showMetadataOverlay {
                        MetadataOverlayView(asset: asset, byteSize: resolvedByteSize)
                            .opacity(isZoomed ? 0 : 1)
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: isZoomed)
            }
        }
        .task(id: asset.localIdentifier) {
            resetZoom(animated: false)
            await loadBaseMediaAndSize()
        }
        .onChange(of: isActive) { _, active in
            handleActiveStateChange(active)
        }
        .onChange(of: isMuted) { _, muted in
            videoController.updateMuted(muted)
        }
        .onDisappear {
            teardownAllMedia()
        }
    }

    @ViewBuilder
    private func zoomableMediaLayer(in containerSize: CGSize) -> some View {
        let canZoom = isActive && !asset.isVideo

        ZStack {
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
                    .tint(.white.opacity(0.7))
            }

            if asset.isLivePhoto && isActive {
                LivePhotoPlayerView(
                    livePhoto: livePhoto,
                    isActive: isActive,
                    isMuted: isMuted,
                    fullPlaybackTrigger: livePlaybackTrigger,
                    isPlaying: $isLivePhotoPlaying
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.22)
                        .onEnded { _ in
                            livePlaybackTrigger += 1
                            HapticManager.shared.tap()
                        },
                    including: isZoomed ? .none : .all
                )
            }

            if asset.isVideo && isActive, let player = videoController.player {
                VideoPlayerView(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: containerSize.width, height: containerSize.height)
        .scaleEffect(asset.isVideo ? 1.0 : currentScale)
        .offset(asset.isVideo ? .zero : panOffset)
        .frame(width: containerSize.width, height: containerSize.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            panGesture(in: containerSize),
            including: (canZoom && isZoomed) ? .all : .none
        )
        .simultaneousGesture(
            doubleTapGesture(in: containerSize),
            including: canZoom ? .all : .none
        )
        .simultaneousGesture(
            magnifyGesture(in: containerSize),
            including: canZoom ? .all : .none
        )
    }

    @ViewBuilder
    private var mediaTypeBadge: some View {
        if asset.isLivePhoto {
            Button {
                if isActive {
                    livePlaybackTrigger += 1
                    HapticManager.shared.tap()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "livephoto")
                        .symbolEffect(.pulse, isActive: isLivePhotoPlaying)
                    Text("LIVE")
                        .fontWeight(.bold)
                }
                .font(.caption2)
                .foregroundStyle(isLivePhotoPlaying ? .yellow : .white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.55), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
        } else if asset.isVideo {
            HStack(spacing: 5) {
                Image(systemName: videoController.isLoadingVideo ? "hourglass" : "video.fill")
                Text(asset.formattedDuration ?? "VIDEO")
                    .fontWeight(.bold)
            }
            .font(.caption2)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
            )
        } else if asset.isScreenshot {
            HStack(spacing: 5) {
                Image(systemName: "camera.viewfinder")
                Text("SCREENSHOT")
                    .fontWeight(.bold)
            }
            .font(.caption2)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.black.opacity(0.55), in: Capsule())
        }
    }

    private var videoProgressBar: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.24))
                        .frame(height: 3)

                    Capsule()
                        .fill(.white)
                        .frame(width: max(0, geo.size.width * videoController.playbackProgress), height: 3)
                }
            }
            .frame(height: 4)

            HStack {
                Text(CleanupFormatters.formatDuration(videoController.elapsedSeconds))
                Spacer()
                Text(asset.formattedDuration ?? "0:00")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
        }
    }

    // MARK: - Zoom & Pan Gestures

    private func magnifyGesture(in containerSize: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                guard isActive, !asset.isVideo else { return }

                let rawScale = lastScale * value.magnification
                let boundedScale = min(max(rawScale, 0.72), maxZoomScale + 0.25)
                currentScale = boundedScale

                if lastScale <= 1.02 && boundedScale > 1.0 {
                    let anchorPoint = CGPoint(
                        x: value.startAnchor.x * containerSize.width,
                        y: value.startAnchor.y * containerSize.height
                    )
                    let delta = CGPoint(
                        x: anchorPoint.x - containerSize.width / 2,
                        y: anchorPoint.y - containerSize.height / 2
                    )
                    let focalPan = CGSize(
                        width: delta.x * (1.0 - boundedScale),
                        height: delta.y * (1.0 - boundedScale)
                    )
                    panOffset = clampedPanOffset(focalPan, scale: boundedScale, containerSize: containerSize)
                } else {
                    panOffset = clampedPanOffset(lastPanOffset, scale: max(boundedScale, minZoomScale), containerSize: containerSize)
                }

                let zoomedNow = boundedScale > 1.02
                if isZoomed != zoomedNow {
                    isZoomed = zoomedNow
                }

                if boundedScale > 1.05 {
                    upgradeToFullResolutionIfNeeded()
                }
            }
            .onEnded { value in
                guard isActive, !asset.isVideo else { return }

                let finalScale = lastScale * value.magnification
                if finalScale < 1.03 {
                    resetZoom(animated: true)
                    return
                }

                let clampedScale = min(max(finalScale, minZoomScale), maxZoomScale)
                let clampedOffset = clampedPanOffset(panOffset, scale: clampedScale, containerSize: containerSize)

                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    currentScale = clampedScale
                    lastScale = clampedScale
                    panOffset = clampedOffset
                    lastPanOffset = clampedOffset
                    isZoomed = true
                }

                if clampedScale > 1.05 {
                    upgradeToFullResolutionIfNeeded()
                }
            }
    }

    private func panGesture(in containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard isActive, !asset.isVideo, isZoomed else { return }
                let proposed = CGSize(
                    width: lastPanOffset.width + value.translation.width,
                    height: lastPanOffset.height + value.translation.height
                )
                panOffset = clampedPanOffset(proposed, scale: currentScale, containerSize: containerSize)
            }
            .onEnded { _ in
                guard isActive, !asset.isVideo, isZoomed else { return }
                lastPanOffset = panOffset
            }
    }

    private func doubleTapGesture(in containerSize: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                guard isActive, !asset.isVideo else { return }

                if currentScale > 1.02 {
                    resetZoom(animated: true)
                    HapticManager.shared.tap()
                } else {
                    let delta = CGPoint(
                        x: value.location.x - containerSize.width / 2,
                        y: value.location.y - containerSize.height / 2
                    )
                    let targetPan = CGSize(
                        width: delta.x * (1.0 - doubleTapZoomScale),
                        height: delta.y * (1.0 - doubleTapZoomScale)
                    )
                    let clampedOffset = clampedPanOffset(targetPan, scale: doubleTapZoomScale, containerSize: containerSize)

                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        currentScale = doubleTapZoomScale
                        lastScale = doubleTapZoomScale
                        panOffset = clampedOffset
                        lastPanOffset = clampedOffset
                        isZoomed = true
                    }

                    HapticManager.shared.tap()
                    upgradeToFullResolutionIfNeeded()
                }
            }
    }

    private func fittedMediaSize(in containerSize: CGSize) -> CGSize {
        guard asset.pixelWidth > 0, asset.pixelHeight > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return containerSize
        }

        let imageAspect = CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
        let containerAspect = containerSize.width / containerSize.height

        if imageAspect > containerAspect {
            let width = containerSize.width
            return CGSize(width: width, height: width / imageAspect)
        } else {
            let height = containerSize.height
            return CGSize(width: height * imageAspect, height: height)
        }
    }

    private func clampedPanOffset(_ proposed: CGSize, scale: CGFloat, containerSize: CGSize) -> CGSize {
        guard scale > minZoomScale else { return .zero }

        let mediaSize = fittedMediaSize(in: containerSize)
        let maxX = max(0, (mediaSize.width * scale - containerSize.width) / 2)
        let maxY = max(0, (mediaSize.height * scale - containerSize.height) / 2)

        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func resetZoom(animated: Bool) {
        let updates = {
            currentScale = minZoomScale
            lastScale = minZoomScale
            panOffset = .zero
            lastPanOffset = .zero
            if isZoomed {
                isZoomed = false
            }
        }

        if animated {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                updates()
            }
        } else {
            updates()
        }
    }

    // MARK: - Media Lifecycle

    private func loadBaseMediaAndSize() async {
        teardownAllMedia()

        let targetID = asset.localIdentifier
        imageRequestID = photoManager.requestCardImage(for: asset) { image, _ in
            guard targetID == asset.localIdentifier else { return }
            if let image, !self.hasLoadedFullRes {
                self.previewImage = image
            }
        }

        if isActive {
            activateRichMediaIfNeeded()
        }

        if let cachedBytes = photoManager.sizeCache.cachedSize(for: asset.localIdentifier) {
            resolvedByteSize = cachedBytes
        } else {
            let computed = await photoManager.sizeCache.byteSize(for: asset)
            if !Task.isCancelled {
                resolvedByteSize = computed
            }
        }
    }

    private func upgradeToFullResolutionIfNeeded() {
        guard !asset.isVideo,
              !asset.isLivePhoto,
              !hasRequestedFullRes,
              !hasLoadedFullRes else {
            return
        }

        hasRequestedFullRes = true
        let targetID = asset.localIdentifier
        fullResRequestID = photoManager.requestFullResolutionImage(for: asset) { fullResImage in
            guard targetID == asset.localIdentifier else { return }
            self.fullResRequestID = PHInvalidImageRequestID
            if let fullResImage {
                self.hasLoadedFullRes = true
                self.previewImage = fullResImage
            }
        }
    }

    private func handleActiveStateChange(_ active: Bool) {
        if active {
            activateRichMediaIfNeeded()
        } else {
            resetZoom(animated: false)
            deactivateRichMediaOnly()
        }
    }

    private func activateRichMediaIfNeeded() {
        if asset.isVideo {
            videoController.activate(for: asset, isMuted: isMuted, photoManager: photoManager)
        } else if asset.isLivePhoto, livePhoto == nil, livePhotoRequestID == PHInvalidImageRequestID {
            let targetID = asset.localIdentifier
            livePhotoRequestID = photoManager.requestLivePhoto(for: asset) { fetchedLivePhoto, isDegraded in
                guard targetID == asset.localIdentifier else { return }
                if let fetchedLivePhoto {
                    self.livePhoto = fetchedLivePhoto
                }
                if !isDegraded {
                    self.livePhotoRequestID = PHInvalidImageRequestID
                }
            }
        }
    }

    private func deactivateRichMediaOnly() {
        if fullResRequestID != PHInvalidImageRequestID {
            photoManager.cancelLiveOrVideoRequest(fullResRequestID)
            fullResRequestID = PHInvalidImageRequestID
            if !hasLoadedFullRes {
                hasRequestedFullRes = false
            }
        }
        if livePhotoRequestID != PHInvalidImageRequestID {
            photoManager.cancelLiveOrVideoRequest(livePhotoRequestID)
            livePhotoRequestID = PHInvalidImageRequestID
        }
        videoController.deactivate(photoManager: photoManager)
    }

    private func teardownAllMedia() {
        if imageRequestID != PHInvalidImageRequestID {
            photoManager.cancelImageRequest(imageRequestID)
            imageRequestID = PHInvalidImageRequestID
        }
        deactivateRichMediaOnly()
        livePhoto = nil
        previewImage = nil
        hasRequestedFullRes = false
        hasLoadedFullRes = false
    }
}
