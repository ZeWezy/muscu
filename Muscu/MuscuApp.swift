import AVFoundation
import SwiftUI

@main
struct MuscuApp: App {
    @UIApplicationDelegateAdaptor(Relais.self) private var relais
    @State private var nav = Navigation()

    init() {
        // Les sons se mélangent à ta musique et respectent le mode silencieux.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
    }

    var body: some Scene {
        WindowGroup { Racine(nav: nav) }
    }
}

/// iOS réveille l'app ici quand un modèle a fini de se télécharger.
final class Relais: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, handleEventsForBackgroundURLSession id: String, completionHandler f: @escaping () -> Void) {
        guard id == Modeles.session else { return f() }
        Modeles.partage.fini = f
    }
}

/// Les écrans, et la barre d'onglets par-dessus.
struct Racine: View {
    let nav: Navigation
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            Ecran(nav: nav).ignoresSafeArea()
            if nav.visible {
                BarreOnglets(nav: nav)
                    .transition(calme ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.spring(duration: 0.35), value: nav.visible)
        .preferredColorScheme(.dark)
    }
}

struct Ecran: UIViewControllerRepresentable {
    let nav: Navigation
    func makeUIViewController(context: Context) -> PageController { PageController(nav: nav) }
    func updateUIViewController(_ c: PageController, context: Context) {}
}
