import Photos
import SwiftUI

struct SwipeCardView: View {
    let asset: PHAsset
    let stackPosition: Int
    let isMuted: Bool
    let showMetadataOverlay: Bool
    let programmaticRequest: ProgrammaticSwipeRequest?
    @Binding var isZoomed: Bool
    let onToggleMute: () -> Void
    let onCommitSwipe: (SwipeDecision) -> Void

    @State private var offset: CGSize = .zero
    @State private var hasCrossedThreshold: Bool = false
    @State private var isExiting: Bool = false

    private let horizontalThreshold: CGFloat = 115
    private let verticalUpThreshold: CGFloat = 115

    private var activeSwipeState: (decision: SwipeDecision, progress: Double)? {
        if offset.height < -24 && abs(offset.height) > abs(offset.width) * 1.1 {
            let progress = min(1.0, max(0.0, Double(-offset.height - 24) / Double(verticalUpThreshold - 24)))
            return (.markSafe, progress)
        }
        if offset.width > 20 {
            let progress = min(1.0, max(0.0, Double(offset.width - 20) / Double(horizontalThreshold - 20)))
            return (.keep, progress)
        }
        if offset.width < -20 {
            let progress = min(1.0, max(0.0, Double(-offset.width - 20) / Double(horizontalThreshold - 20)))
            return (.trash, progress)
        }
        return nil
    }

    private var rotationAngle: Angle {
        Angle.degrees(Double(offset.width / 22.0))
    }

    private var depthScale: CGFloat {
        1.0 - CGFloat(stackPosition) * 0.045
    }

    private var depthVerticalOffset: CGFloat {
        CGFloat(stackPosition) * 12.0
    }

    var body: some View {
        ZStack {
            MediaContentView(
                asset: asset,
                isActive: stackPosition == 0 && !isExiting,
                isMuted: isMuted,
                showMetadataOverlay: showMetadataOverlay,
                isZoomed: stackPosition == 0 ? $isZoomed : .constant(false),
                onToggleMute: onToggleMute
            )

            // Directional border glow & stamp
            if stackPosition == 0, !isZoomed, let swipe = activeSwipeState, swipe.progress > 0.04 {
                stampOverlay(decision: swipe.decision, progress: swipe.progress)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(borderColor, lineWidth: (!isZoomed && activeSwipeState != nil) ? 3 : 1)
        )
        .shadow(color: .black.opacity(stackPosition == 0 ? 0.45 : 0.25), radius: stackPosition == 0 ? 18 : 8, x: 0, y: 10)
        .scaleEffect(depthScale)
        .offset(x: stackPosition == 0 ? offset.width : 0, y: stackPosition == 0 ? offset.height : depthVerticalOffset)
        .rotationEffect(stackPosition == 0 ? rotationAngle : .zero)
        .allowsHitTesting(stackPosition == 0 && !isExiting)
        .gesture(dragGesture, including: isZoomed ? .subviews : .all)
        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: stackPosition)
        .onChange(of: isZoomed) { _, zoomed in
            if zoomed && !isExiting {
                hasCrossedThreshold = false
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    offset = .zero
                }
            }
        }
        .onChange(of: programmaticRequest) { _, request in
            guard stackPosition == 0,
                  !isZoomed,
                  let request,
                  request.assetID == asset.localIdentifier else {
                return
            }
            performExit(decision: request.decision, fromManualDrag: false)
        }
    }

    private var borderColor: Color {
        guard stackPosition == 0, !isZoomed, let swipe = activeSwipeState else {
            return .white.opacity(0.14)
        }
        return swipe.decision.stampColor.opacity(0.35 + swipe.progress * 0.65)
    }

    @ViewBuilder
    private func stampOverlay(decision: SwipeDecision, progress: Double) -> some View {
        ZStack {
            decision.stampColor.opacity(0.14 * progress)

            switch decision {
            case .keep:
                VStack {
                    HStack {
                        stampBadge(decision: decision, progress: progress)
                            .rotationEffect(.degrees(-14))
                        Spacer()
                    }
                    Spacer()
                }
                .padding(24)

            case .trash:
                VStack {
                    HStack {
                        Spacer()
                        stampBadge(decision: decision, progress: progress)
                            .rotationEffect(.degrees(14))
                    }
                    Spacer()
                }
                .padding(24)

            case .markSafe:
                VStack {
                    Spacer()
                    stampBadge(decision: decision, progress: progress)
                        .padding(.bottom, 76)
                }
                .padding(24)
            }
        }
        .allowsHitTesting(false)
    }

    private func stampBadge(decision: SwipeDecision, progress: Double) -> some View {
        HStack(spacing: 6) {
            Image(systemName: decision.stampIcon)
            Text(decision.stampTitle)
        }
        .font(.title3.weight(.black))
        .foregroundStyle(decision.stampColor)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(decision.stampColor, lineWidth: 2.5)
        )
        .opacity(min(1.0, progress * 1.2))
        .scaleEffect(0.84 + 0.16 * progress)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard stackPosition == 0, !isExiting, !isZoomed else { return }
                offset = value.translation

                if let swipe = activeSwipeState, swipe.progress >= 1.0 {
                    if !hasCrossedThreshold {
                        hasCrossedThreshold = true
                        HapticManager.shared.thresholdCrossed()
                    }
                } else if (activeSwipeState?.progress ?? 0) < 0.78 {
                    hasCrossedThreshold = false
                }
            }
            .onEnded { value in
                guard stackPosition == 0, !isExiting else { return }
                guard !isZoomed else {
                    hasCrossedThreshold = false
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        offset = .zero
                    }
                    return
                }

                let translation = value.translation
                let predicted = value.predictedEndTranslation

                if (translation.height < -verticalUpThreshold || (translation.height < -48 && predicted.height < -220)),
                   abs(translation.height) > abs(translation.width) {
                    performExit(decision: .markSafe, fromManualDrag: true)
                    return
                }

                if translation.width > horizontalThreshold || (translation.width > 48 && predicted.width > 190) {
                    performExit(decision: .keep, fromManualDrag: true)
                    return
                }

                if translation.width < -horizontalThreshold || (translation.width < -48 && predicted.width < -190) {
                    performExit(decision: .trash, fromManualDrag: true)
                    return
                }

                hasCrossedThreshold = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    offset = .zero
                }
            }
    }

    private func performExit(decision: SwipeDecision, fromManualDrag: Bool) {
        guard !isExiting else { return }
        isExiting = true

        if fromManualDrag {
            HapticManager.shared.swipeCommitted(for: decision)
        }

        let targetOffset: CGSize
        switch decision {
        case .keep:
            targetOffset = CGSize(width: 620, height: offset.height + 50)
        case .trash:
            targetOffset = CGSize(width: -620, height: offset.height + 50)
        case .markSafe:
            targetOffset = CGSize(width: offset.width * 0.35, height: -760)
        }

        withAnimation(.easeIn(duration: 0.21)) {
            offset = targetOffset
        }

        Task {
            try? await Task.sleep(for: .milliseconds(210))
            onCommitSwipe(decision)
        }
    }
}
