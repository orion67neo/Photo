import AVFoundation
import Observation
import Photos
import SwiftUI
import UIKit

final class PlayerLayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        guard let avLayer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer")
        }
        return avLayer
    }
}

/// UIViewRepresentable backed directly by `AVPlayerLayer` for zero-clutter video cards.
struct VideoPlayerView: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.backgroundColor = UIColor.clear.cgColor
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class VideoObserverCleanup: @unchecked Sendable {
    var endObserver: NSObjectProtocol?
    var timeObserverToken: Any?
    weak var observedPlayer: AVPlayer?

    func invalidate() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let timeObserverToken, let observedPlayer {
            observedPlayer.removeTimeObserver(timeObserverToken)
        }
        self.timeObserverToken = nil
        self.observedPlayer = nil
    }

    deinit {
        invalidate()
    }
}

/// Manages single-card `AVPlayer` creation, infinite loop playback, progress tracking,
/// and immediate teardown when a card leaves the top of the stack.
@MainActor
@Observable
final class CardVideoPlayerController {
    private(set) var player: AVPlayer?
    private(set) var isLoadingVideo: Bool = false
    private(set) var playbackProgress: Double = 0
    private(set) var elapsedSeconds: TimeInterval = 0

    @ObservationIgnored private var requestID: PHImageRequestID = PHInvalidImageRequestID
    @ObservationIgnored private var observerCleanup = VideoObserverCleanup()
    @ObservationIgnored private var activeAssetID: String?

    func activate(for asset: PHAsset, isMuted: Bool, photoManager: PhotoLibraryManager) {
        guard asset.isVideo else { return }
        if activeAssetID == asset.localIdentifier && (player != nil || isLoadingVideo) {
            player?.isMuted = isMuted
            return
        }

        deactivate(photoManager: photoManager)
        activeAssetID = asset.localIdentifier
        isLoadingVideo = true

        let targetAssetID = asset.localIdentifier
        let totalDuration = max(asset.duration, 0.1)

        requestID = photoManager.requestVideoPlayerItem(for: asset) { [weak self] playerItem in
            guard let self, self.activeAssetID == targetAssetID else { return }
            self.requestID = PHInvalidImageRequestID
            self.isLoadingVideo = false

            guard let playerItem else { return }

            let newPlayer = AVPlayer(playerItem: playerItem)
            newPlayer.isMuted = isMuted
            newPlayer.actionAtItemEnd = .none

            self.observerCleanup.endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: playerItem,
                queue: .main
            ) { [weak newPlayer] _ in
                newPlayer?.seek(to: .zero)
                newPlayer?.play()
            }

            let interval = CMTime(seconds: 0.15, preferredTimescale: 600)
            self.observerCleanup.observedPlayer = newPlayer
            self.observerCleanup.timeObserverToken = newPlayer.addPeriodicTimeObserver(
                forInterval: interval,
                queue: .main
            ) { [weak self] currentTime in
                let seconds = CMTimeGetSeconds(currentTime)
                guard seconds.isFinite else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.elapsedSeconds = seconds
                    self.playbackProgress = min(max(seconds / totalDuration, 0), 1)
                }
            }

            self.player = newPlayer
            newPlayer.play()
        }
    }

    func updateMuted(_ isMuted: Bool) {
        player?.isMuted = isMuted
    }

    func deactivate(photoManager: PhotoLibraryManager) {
        if requestID != PHInvalidImageRequestID {
            photoManager.cancelLiveOrVideoRequest(requestID)
            requestID = PHInvalidImageRequestID
        }

        observerCleanup.invalidate()

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        activeAssetID = nil
        isLoadingVideo = false
        playbackProgress = 0
        elapsedSeconds = 0
    }
}
