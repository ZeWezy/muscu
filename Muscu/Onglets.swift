import Observation
import SwiftUI

/// Les cinq parties de l'app.
enum Onglet: String, CaseIterable, Identifiable {
    case jour, sport, repas, progres, coach

    var id: String { rawValue }

    var titre: String {
        switch self {
        case .jour: "Aujourd’hui"
        case .sport: "Sport"
        case .repas: "Repas"
        case .progres: "Progrès"
        case .coach: "Coach"
        }
    }

    var symbole: String {
        switch self {
        case .jour: "house"
        case .sport: "dumbbell"
        case .repas: "fork.knife"
        case .progres: "chart.line.uptrend.xyaxis"
        case .coach: "sparkle"
        }
    }
}

/// Ce que la page annonce à la navigation : partie ouverte, couleur choisie, barre visible ou non.
@MainActor @Observable
final class Navigation {
    var choisi = Onglet.jour
    var visible = false
    var point = false
    var accent = Color(hexa: "#7a3dff") ?? .purple
    var clair = Color(hexa: "#b9a2ff") ?? .purple
    @ObservationIgnored var ouvrir: (Onglet) -> Void = { _ in }

    func maj(_ b: [String: Any]) {
        if let s = b["sel"] as? String, let o = Onglet(rawValue: s) { choisi = o }
        visible = b["on"] as? Bool ?? false
        point = b["point"] as? Bool ?? false
    }

    func couleurs(_ b: [String: Any]) {
        if let c = (b["accent"] as? String).flatMap(Color.init(hexa:)) { accent = c }
        if let c = (b["clair"] as? String).flatMap(Color.init(hexa:)) { clair = c }
    }

    func toucher(_ o: Onglet) {
        choisi = o
        ouvrir(o)
    }
}

/// La barre du bas.
struct BarreOnglets: View {
    let nav: Navigation

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Onglet.allCases) { o in
                BoutonOnglet(onglet: o, actif: nav.choisi == o, point: o == .coach && nav.point, couleur: nav.clair) { nav.toucher(o) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .frame(height: 64)
        .background {
            Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.55))
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5) }
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Menu")
    }
}

struct BoutonOnglet: View {
    let onglet: Onglet
    let actif: Bool
    let point: Bool
    let couleur: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: onglet.symbole)
                    .symbolVariant(actif ? .fill : .none)
                    .font(.system(size: 22, weight: .medium))
                    .frame(height: 26)
                    .symbolEffect(.bounce, value: actif)
                    .overlay(alignment: .topTrailing) {
                        if point { Pastille(couleur: couleur).offset(x: 5, y: -1) }
                    }
                Text(onglet.titre).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(actif ? couleur : Color(white: 0.66))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(Appui())
        .accessibilityLabel(onglet.titre)
        .accessibilityValue(point ? "Le coach a un conseil" : "")
        .accessibilityAddTraits(actif ? .isSelected : [])
    }
}

/// Signale un conseil en attente.
struct Pastille: View {
    let couleur: Color
    var body: some View { Circle().fill(couleur).frame(width: 8, height: 8) }
}

/// Le bouton s'enfonce un peu sous le doigt.
struct Appui: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calme

    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .scaleEffect(c.isPressed && !calme ? 0.92 : 1)
            .opacity(c.isPressed ? 0.75 : 1)
            .animation(.spring(duration: 0.25), value: c.isPressed)
    }
}

extension Color {
    /// « #7a3dff »
    init?(hexa: String) {
        guard hexa.count == 7, hexa.hasPrefix("#"), let n = Int(hexa.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
}
