import SwiftUI
import TouchDeckKit

struct SensorKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten

    var body: some View {
        let messwerte = Messwerte.aktuell
        let (erster, zweiter) = (daten.werte["haupt"] ?? "", daten.werte["zweit"] ?? "")
        let haupt = messwerte.werte[erster]
        let zweit = messwerte.werte[zweiter]
        let farbe = Theme.farbe(daten.farbe)
        Glas {
            VStack(alignment: .leading, spacing: 0) {
                Ueberschrift(text: daten.titel ?? "Sensor")
                HStack(alignment: .firstTextBaseline, spacing: 0.8 * u) {
                    Text(haupt?.zahl ?? "–").schrift(u, 6, .bold)
                    Text(haupt?.einheit ?? "").schrift(u, 3, .bold).foregroundStyle(Theme.einheit)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                if let zusatz = haupt?.zusatz {
                    Text(zusatz).schrift(u, 1.6).foregroundStyle(Theme.gedimmt).lineLimit(1).minimumScaleFactor(0.6)
                }
                HStack(spacing: 0.5 * u) {
                    if let symbol = zweit?.symbol { Image(systemName: symbol) }
                    Text(zweit?.zweitText ?? (haupt == nil ? "nicht verbunden" : zweiter.isEmpty ? " " : "–"))
                }
                .schrift(u, 1.8)
                .foregroundStyle(zweit?.farbe ?? Theme.gedimmt)
                .lineLimit(1)
                .padding(.bottom, 0.5 * u)
                Verlauf(haupt: messwerte.verlauf(erster), zweit: messwerte.verlauf(zweiter),
                        farbe: farbe, zweitFarbe: zweit?.farbe ?? farbe)
            }
        }
    }
}

/// Hauptwert als gefüllte Linie, Zweitwert gestrichelt.
struct Verlauf: View {
    var haupt: [Double]
    var zweit: [Double]
    var farbe: Color
    var zweitFarbe: Color

    var body: some View {
        Linienbild { g in
            // Neuester Wert rechts; die Kurve wächst nach links, bis der Zeitraum gefüllt ist.
            func punkte(_ werte: [Double]) -> [CGPoint] {
                werte.enumerated().map {
                    CGPoint(x: g.width * (1 - Double(werte.count - 1 - $0.offset) / Double(Messwerte.laenge - 1)),
                            y: g.height * (1 - min(max($0.element, 0), 1)))
                }
            }
            var kurven: [Kurve] = []
            if haupt.count > 1 {
                let p = punkte(haupt)
                var linie = Path()
                linie.addLines(p)
                var flaeche = linie
                flaeche.addLine(to: CGPoint(x: g.width, y: g.height))
                flaeche.addLine(to: CGPoint(x: p[0].x, y: g.height))
                flaeche.closeSubpath()
                kurven.append(Kurve(flaeche, fuellung: farbe.opacity(0.16)))
                kurven.append(Kurve(linie, strich: farbe, breite: max(g.height / 40, 1.2)))
            }
            if zweit.count > 1 {
                var linie = Path()
                linie.addLines(punkte(zweit))
                kurven.append(Kurve(linie, strich: zweitFarbe, breite: max(g.height / 55, 1), strichelung: [5, 4]))
            }
            return kurven
        }
    }
}

struct MesswertWahl: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Inhalt") {
            zeile("Hauptwert", "haupt")
            zeile("Zweiter Wert", "zweit")
            if daten.werte["zweit"]?.isEmpty == false { Button("Zweiten Wert entfernen") { daten.werte["zweit"] = nil } }
        }
    }

    private func zeile(_ name: String, _ schluessel: String) -> some View {
        ZielZeile(titel: name, wert: daten.werte[schluessel].flatMap { Messwerte.namen[$0] } ?? "keiner") {
            let werte = Messwerte.aktuell.werte
            if let id = ZielWahl.waehlen(vorher: daten.werte[schluessel].map { [$0] } ?? [], {
                Self.liste(werte, titel: name + " wählen")
            })?.first {
                daten.werte[schluessel] = id
            }
        }
    }

    static func liste(_ werte: [String: Messwerte.Groesse], titel: String) -> Zielliste {
        let bereiche = [("cpu", "Prozessor"), ("gpu", "Grafik"), ("ram", "Speicher"), ("mac", "Mac"),
                        ("ssd", "Mac"), ("wlan", "Netz"), ("netz", "Netz"), ("akku", "Akku")]
        // Ohne eingebauten Akku gibt es diese Gruppe nicht.
        let hatAkku = werte["akku.stand"] != nil
        let ziele = Messwerte.namen.filter { hatAkku || !$0.key.hasPrefix("akku.") }.map { id, name in
            let kurz = String(id.prefix { $0 != "." })
            let gruppe = bereiche.first { $0.0 == kurz }?.1 ?? "Sonstiges"
            let g = werte[id]
            return Ziel(id: id, name: name, gruppe: gruppe, ort: gruppe, symbol: "gauge.with.dots.needle.50percent",
                        stand: g.map { "\($0.zahl) \($0.einheit)" } ?? "")
        }
        .sorted { $0.name < $1.name }
        let gruppen = ["Prozessor", "Grafik", "Speicher", "Netz", "Mac"] + (hatAkku ? ["Akku"] : [])
        return Zielliste(art: "messwert", titel: titel, ziele: ziele,
                         orte: gruppen.map { Zielort(id: $0, name: $0) }, gruppen: gruppen)
    }
}
