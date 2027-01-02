import SwiftUI
import TouchDeckKit

/// Lässt Schrift und Zeichen mit der Kachel wachsen, statt freien Platz leer zu lassen.
/// Alle Maße hängen an `u`; eine Kachel mit größerem `u` ordnet sich an wie eine entsprechend kleinere Kachel.
struct Kachelschrift: ViewModifier {
    @Environment(\.u) private var u
    var typ: String

    /// Mehr wirkt neben den anderen Kacheln zu wuchtig.
    static let hoechstens: CGFloat = 1.6

    /// Größe in `u`, ab der die Schrift wächst; kleiner passt der Inhalt gerade noch gut hinein.
    /// Was fehlt, bleibt unverändert: Wetter, Kalender und FRITZ!Box richten sich selbst nach ihrer Größe,
    /// beim Mischpult liegen die Bedienelemente auf festen Plätzen.
    static let grundmass: [String: CGSize] = [
        "sensor": CGSize(width: 20, height: 15), "laufwerke": CGSize(width: 20, height: 15),
        "akku": CGSize(width: 25, height: 24), "uhr": CGSize(width: 20, height: 13),
        "zwischenablage": CGSize(width: 40, height: 10), "downloads": CGSize(width: 40, height: 10),
        "programme": CGSize(width: 36, height: 26), "ton": CGSize(width: 44, height: 25),
        "timer": CGSize(width: 30, height: 25), "countdown": CGSize(width: 25, height: 21),
        "termin": CGSize(width: 45, height: 28), "abfahrten": CGSize(width: 42, height: 25),
        "synology": CGSize(width: 41, height: 32), "sicherungsstatus": CGSize(width: 25, height: 25),
        "timemachine": CGSize(width: 41, height: 32), "nachrichten": CGSize(width: 41, height: 30),
        "haWert": CGSize(width: 20, height: 20), "haAuto": CGSize(width: 36, height: 30),
        "claude": CGSize(width: 34, height: 19), "spotify": CGSize(width: 60, height: 40),
        "regenradar": CGSize(width: 40, height: 17), "luft": CGSize(width: 30, height: 32),
    ]

    /// 1 bis `hoechstens`: Kleiner als bisher wird nie etwas.
    static func faktor(_ typ: String, _ flaeche: CGSize, _ u: CGFloat) -> CGFloat {
        guard u > 0, let mass = grundmass[typ] else { return 1 }
        return min(max(min(flaeche.width / (mass.width * u), flaeche.height / (mass.height * u)), 1), hoechstens)
    }

    func body(content: Content) -> some View {
        GeometryReader { g in
            content
                .environment(\.u, u * Self.faktor(typ, g.size, u))
                // Ecken und Ränder bleiben in allen Kacheln gleich.
                .environment(\.rahmenmass, u)
                .frame(width: g.size.width, height: g.size.height)
        }
    }
}
