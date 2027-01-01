import SwiftUI
import TouchDeckKit

/// Was eine HA-Kachel aus Zustand und Einstellung zeigt.
struct HAAnzeige: Equatable {
    enum Form: String, CaseIterable {
        case ring, zahl, status, schalter

        var name: String {
            switch self {
            case .ring: "Ring"
            case .zahl: "Zahl"
            case .status: "Status"
            case .schalter: "Schalter"
            }
        }
    }

    enum Ton: Equatable { case cyan, temperatur, blau, rot, gold, gruen, orange, grau }

    var form: Form
    var text: String
    var symbol: String
    var ton: Ton
    var anteil = 0.0
    var an = false

    init?(_ id: String, _ z: HAZustand, darstellung: String?) {
        guard z.wert != "unavailable", z.wert != "unknown" else { return nil }
        let bereich = String(id.prefix { $0 != "." })
        let zahl = Double(z.wert)
        let temperatur = z.art == "temperature" || z.einheit == "°C"
        // Schalter gibt es nur, wenn er ausdrücklich gewählt ist: Antippen schaltet wirklich.
        form = darstellung.flatMap(Form.init) ?? (temperatur && zahl != nil ? .ring : zahl != nil ? .zahl : .status)
        an = ["on", "open", "unlocked", "home", "playing"].contains(z.wert)

        if let zahl {
            let stellen = temperatur || abs(zahl) < 10 && zahl != zahl.rounded() ? 1 : 0
            let formatiert = zahl.formatted(.number.precision(.fractionLength(stellen)).locale(Locale(identifier: "de_DE")))
            text = temperatur && form == .ring ? formatiert + "°" : [formatiert, z.einheit].compactMap { $0 }.joined(separator: " ")
        } else {
            text = Self.wort(z.wert, art: z.art, bereich: bereich)
        }

        if temperatur, let zahl {
            symbol = "thermometer.medium"
            ton = zahl < 19 ? .blau : zahl > 24 ? .rot : .temperatur
            anteil = (zahl - 10) / 20 // Bereich 10 bis 30 °C
        } else {
            anteil = (zahl ?? 0) / 100
            (symbol, ton) = Self.aussehen(id: id, art: z.art, bereich: bereich, an: an, zahl: zahl != nil)
        }
        anteil = min(max(anteil, 0), 1)
    }

    private static func wort(_ wert: String, art: String?, bereich: String) -> String {
        switch wert {
        case "on": ["door", "window", "garage_door", "opening"].contains(art) ? "offen" : "an"
        case "off": ["door", "window", "garage_door", "opening"].contains(art) ? "zu" : "aus"
        case "open": "offen"
        case "closed": "zu"
        case "locked": "verriegelt"
        case "unlocked": "entriegelt"
        case "home": "zu Hause"
        case "not_home": "abwesend"
        default: wert
        }
    }

    private static func aussehen(id: String, art: String?, bereich: String, an: Bool, zahl: Bool) -> (String, Ton) {
        if id.contains("solar") || id.contains("pv_") { return ("sun.max.fill", .gold) }
        switch art {
        case "door", "garage_door", "opening":
            return (an ? "door.left.hand.open" : "door.left.hand.closed", an ? .orange : .gruen)
        case "window": return (an ? "window.vertical.open" : "window.vertical.closed", an ? .orange : .gruen)
        case "motion", "occupancy": return ("figure.walk", an ? .orange : .gruen)
        case "power", "energy": return ("bolt.fill", .cyan)
        case "humidity": return ("humidity.fill", .blau)
        case "battery": return ("battery.75percent", .gruen)
        default: break
        }
        switch bereich {
        case "light": return (an ? "lightbulb.fill" : "lightbulb", an ? .gold : .grau)
        case "switch", "input_boolean": return ("power", an ? .gruen : .grau)
        case "fan": return ("fan", an ? .cyan : .grau)
        case "lock": return (an ? "lock.open.fill" : "lock.fill", an ? .orange : .gruen)
        case "cover": return (an ? "blinds.horizontal.open" : "blinds.horizontal.closed", .cyan)
        case "person", "device_tracker": return ("person.fill", an ? .gruen : .grau)
        default: return (zahl ? "gauge.medium" : "circle.fill", .cyan)
        }
    }
}

struct HAKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    private var ha: HomeAssistant { .aktuell }

    var body: some View {
        let id = daten.werte["entitaet"] ?? ""
        let zustand = ha.zustaende[id]
        let d = zustand.flatMap { HAAnzeige(id, $0, darstellung: daten.darstellung) }
        Glas(ausrichtung: .center) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if ausloeser(id) {
                    Image(systemName: id.hasPrefix("scene.") ? "sparkles" : "play.rectangle.fill")
                        .schrift(u, 7).foregroundStyle(ha.verbunden ? Theme.cyan : Theme.gedimmt)
                } else if let d {
                    mitte(d)
                } else {
                    Text("–").schrift(u, 6, .bold)
                    Text(grund(id, zustand)).schrift(u, 1.6).foregroundStyle(Theme.gedimmt)
                }
                Spacer(minLength: 0)
                Text(titel(zustand) + (d?.form == .status ? " " + (d?.text ?? "") : ""))
                    .schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .background {
                if let punkte = ha.verlauf[id], !ausloeser(id) {
                    HAVerlaufBild(punkte: punkte, farbe: d.map { Theme.farbe($0.ton) } ?? Theme.gedimmt)
                }
            }
        }
        .task(id: ha.verbunden ? id : "") { if !ausloeser(id) { ha.verlaufHolen(id) } }
        // Nur Schalter und Auslöser fangen den Tipp ab; sonst öffnet die App Home Assistant.
        .modifier(Schalten(an: d?.form == .schalter || ausloeser(id)) { ha.ausloesen(id) })
    }

    private func ausloeser(_ id: String) -> Bool {
        ["scene", "script", "button", "input_button"].contains(String(id.prefix { $0 != "." }))
    }

    @ViewBuilder private func mitte(_ d: HAAnzeige) -> some View {
        let farbe = Theme.farbe(d.ton)
        switch d.form {
        case .ring:
            Ring(anteil: d.anteil, farbe: farbe, durchmesser: 12) { Text(d.text).schrift(u, 2.8, .bold).frame(width: 9 * u) }
        case .zahl:
            Image(systemName: d.symbol).schrift(u, 6).foregroundStyle(farbe).frame(height: 8 * u)
            Text(d.text).schrift(u, 2.8, .bold)
        case .status:
            Image(systemName: d.symbol).schrift(u, 9).foregroundStyle(farbe)
        case .schalter:
            Image(systemName: d.symbol).schrift(u, 6).foregroundStyle(farbe).frame(height: 8 * u)
            Capsule().fill(d.an ? Theme.gruen.opacity(0.8) : .white.opacity(0.15))
                .frame(width: 8 * u, height: 4 * u)
                .overlay(alignment: d.an ? .trailing : .leading) { Circle().fill(.white).padding(0.4 * u) }
        }
    }

    private func titel(_ zustand: HAZustand?) -> String {
        if let t = daten.titel, !t.isEmpty { return t }
        return zustand?.name ?? "HA-Wert"
    }

    private func grund(_ id: String, _ zustand: HAZustand?) -> String {
        if id.isEmpty { return "nicht eingerichtet" }
        if !ha.verbunden { return "nicht verbunden" }
        return zustand == nil ? "nicht gefunden" : "nicht verfügbar"
    }
}

private struct Schalten: ViewModifier {
    var an: Bool
    var tun: () -> Void

    func body(content: Content) -> some View {
        if an { content.contentShape(Rectangle()).onTapGesture(perform: tun) } else { content }
    }
}

extension Theme {
    static func farbe(_ ton: HAAnzeige.Ton) -> Color {
        switch ton {
        case .cyan: cyan
        case .temperatur: temperatur
        case .blau: blau
        case .rot: rot
        case .gold: gold
        case .gruen: gruen
        case .orange: orange
        case .grau: gedimmt
        }
    }
}
