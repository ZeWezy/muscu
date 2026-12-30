import UIKit

/// Les vibrations de l'app, de la plus légère à la fin de séance.
@MainActor
enum Vibration: String {
    case cran, doux, moyen, fort, ok, fin

    func jouer() {
        switch self {
        case .cran: UISelectionFeedbackGenerator().selectionChanged()
        case .doux: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .moyen: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .fort: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case .ok: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .fin:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            }
        }
    }
}
