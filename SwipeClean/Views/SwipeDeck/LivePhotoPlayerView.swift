import Photos
import PhotosUI
import SwiftUI

/// Wraps UIKit `PHLivePhotoView` to render Apple Live Photos with gentle auto-hint playback
/// and on-demand full playback without interfering with SwiftUI card drag gestures.
struct LivePhotoPlayerView: UIViewRepresentable {
    let livePhoto: PHLivePhoto?
    let isActive: Bool
    let isMuted: Bool
    let fullPlaybackTrigger: Int
    @Binding var isPlaying: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.isMuted = isMuted
        view.isUserInteractionEnabled = false
        view.playbackGestureRecognizer.isEnabled = false
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        context.coordinator.parent = self

        if uiView.isMuted != isMuted {
            uiView.isMuted = isMuted
        }

        if uiView.livePhoto !== livePhoto {
            uiView.livePhoto = livePhoto
            context.coordinator.hasPlayedHint = false
        }

        guard isActive, livePhoto != nil else {
            uiView.stopPlayback()
            return
        }

        if context.coordinator.lastPlaybackTrigger != fullPlaybackTrigger {
            context.coordinator.lastPlaybackTrigger = fullPlaybackTrigger
            uiView.startPlayback(with: .full)
        } else if !context.coordinator.hasPlayedHint {
            context.coordinator.hasPlayedHint = true
            uiView.startPlayback(with: .hint)
        }
    }

    final class Coordinator: NSObject, PHLivePhotoViewDelegate {
        var parent: LivePhotoPlayerView
        var hasPlayedHint: Bool = false
        var lastPlaybackTrigger: Int = 0

        init(parent: LivePhotoPlayerView) {
            self.parent = parent
        }

        func livePhotoView(
            _ livePhotoView: PHLivePhotoView,
            willBeginPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle
        ) {
            Task { @MainActor [weak self] in
                self?.parent.isPlaying = true
            }
        }

        func livePhotoView(
            _ livePhotoView: PHLivePhotoView,
            didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle
        ) {
            Task { @MainActor [weak self] in
                self?.parent.isPlaying = false
            }
        }
    }
}
