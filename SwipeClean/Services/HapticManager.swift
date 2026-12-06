import Foundation
import UIKit

/// Centralized haptic feedback coordinator for swipe interactions and batch operations.
@MainActor
final class HapticManager {
    static let shared = HapticManager()

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: "hapticsEnabled") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "hapticsEnabled")
    }

    private init() {}

    func prepareForSwipe() {
        guard isEnabled else { return }
        lightImpact.prepare()
        mediumImpact.prepare()
        selectionGenerator.prepare()
    }

    func thresholdCrossed() {
        guard isEnabled else { return }
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    func swipeCommitted(for decision: SwipeDecision) {
        guard isEnabled else { return }
        switch decision {
        case .keep:
            lightImpact.impactOccurred(intensity: 0.85)
        case .trash:
            mediumImpact.impactOccurred(intensity: 0.95)
        case .markSafe:
            notificationGenerator.notificationOccurred(.success)
        }
    }

    func undo() {
        guard isEnabled else { return }
        rigidImpact.impactOccurred(intensity: 0.7)
    }

    func tap() {
        guard isEnabled else { return }
        lightImpact.impactOccurred(intensity: 0.6)
    }

    func batchDeleteSuccess() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.success)
    }

    func error() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.error)
    }
}
