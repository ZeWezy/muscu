import AVFoundation
import SwiftUI

@main
struct MuscuApp: App {
    init() {
        // Les sons se mélangent à ta musique et respectent le mode silencieux.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
    }

    var body: some Scene {
        WindowGroup {
            Ecran().ignoresSafeArea().background(Color(red: 8 / 255, green: 7 / 255, blue: 13 / 255))
        }
    }
}

struct Ecran: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PageController { PageController() }
    func updateUIViewController(_ c: PageController, context: Context) {}
}
