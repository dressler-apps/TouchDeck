import SwiftUI

public enum Theme {
    public static let text = Color(hex: 0xDFF6FF)
    public static let gedimmt = Color(hex: 0x9FB6D8)
    public static let einheit = Color(hex: 0x8AA4C8)
    public static let ueberschrift = Color(hex: 0x6FDCFF)
    public static let cyan = Color(hex: 0x35F2FF)
    public static let blau = Color(hex: 0x35C8FF)
    public static let violett = Color(hex: 0x8F9BFF)
    public static let pink = Color(hex: 0xFF5FD2)
    public static let orange = Color(hex: 0xFFB340)
    public static let gold = Color(hex: 0xFFC14D)
    public static let claude = Color(hex: 0xE07A52)
    public static let temperatur = Color(hex: 0xFF8A4D)
    public static let gruen = Color(hex: 0x3DDC84)
    /// Gate: nicht grün, das sind schon die Pegel.
    public static let gate = violett
    public static let rot = Color(hex: 0xFF5470)
    public static let hintergrund = Color(hex: 0x03040C)

    public static func farbe(_ name: String?) -> Color {
        switch name {
        case "violett": violett
        case "pink": pink
        case "orange": orange
        case "gruen": gruen
        case "rot": rot
        case "blau": blau
        case "gold": gold
        default: cyan
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

public extension EnvironmentValues {
    /// 1 % der Fensterhöhe. Alle Maße sind Vielfache davon.
    @Entry var u: CGFloat = 7.2
    /// Maß für Ecken und Ränder der Kachel, wenn `u` darin für größere Schrift angehoben ist.
    @Entry var rahmenmass: CGFloat?
}

public extension View {
    func schrift(_ u: CGFloat, _ groesse: CGFloat, _ gewicht: Font.Weight = .regular) -> some View {
        font(.system(size: groesse * u, weight: gewicht))
    }
}

/// Glaskachel mit Leuchtrand.
public struct Glas<Inhalt: View>: View {
    @Environment(\.u) private var u
    public var waagerecht: CGFloat = 1.8
    public var senkrecht: CGFloat = 1.4
    public var ausrichtung: Alignment = .topLeading
    @ViewBuilder public var inhalt: Inhalt

    public init(waagerecht: CGFloat = 1.8, senkrecht: CGFloat = 1.4, ausrichtung: Alignment = .topLeading,
                @ViewBuilder inhalt: () -> Inhalt) {
        (self.waagerecht, self.senkrecht, self.ausrichtung, self.inhalt) = (waagerecht, senkrecht, ausrichtung, inhalt())
    }

    public var body: some View {
        inhalt.modifier(Glasrahmen(waagerecht: waagerecht, senkrecht: senkrecht, ausrichtung: ausrichtung))
    }
}

/// Eigener Typ statt eines weiteren Felds in `Glas`: Dessen Aufbau steckt in schon gebauten Plugins.
private struct Glasrahmen: ViewModifier {
    @Environment(\.u) private var u
    @Environment(\.rahmenmass) private var rahmenmass
    var waagerecht: CGFloat
    var senkrecht: CGFloat
    var ausrichtung: Alignment

    func body(content: Content) -> some View {
        let mass = rahmenmass ?? u
        content
            .padding(.horizontal, waagerecht * mass)
            .padding(.vertical, senkrecht * mass)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: ausrichtung)
            .background(Erhaben(radius: 2.6, farbe: Color(hex: 0x18213A)).environment(\.u, mass))
    }
}

public struct Ueberschrift: View {
    @Environment(\.u) private var u
    public var text: String
    public init(text: String) { self.text = text }
    public var body: some View {
        Text(text.uppercased())
            .schrift(u, 1.6)
            .kerning(0.45 * u)
            .foregroundStyle(Theme.ueberschrift)
            .lineLimit(1)
    }
}

/// Leuchtring mit Inhalt in der Mitte.
public struct Ring<Mitte: View>: View {
    @Environment(\.u) private var u
    public var anteil: Double
    public var farbe: Color
    public var durchmesser: CGFloat
    @ViewBuilder public var mitte: Mitte

    public init(anteil: Double, farbe: Color, durchmesser: CGFloat, @ViewBuilder mitte: () -> Mitte) {
        (self.anteil, self.farbe, self.durchmesser, self.mitte) = (anteil, farbe, durchmesser, mitte())
    }

    public var body: some View {
        let breite = durchmesser * u * 0.09
        ZStack {
            Circle().stroke(.white.opacity(0.08), lineWidth: breite)
            Circle().trim(from: 0, to: min(max(anteil, 0), 1))
                .stroke(farbe, style: StrokeStyle(lineWidth: breite, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: farbe.opacity(0.8), radius: 0.5 * u)
            mitte
        }
        .padding(breite / 2)
        .frame(width: durchmesser * u, height: durchmesser * u)
    }
}
