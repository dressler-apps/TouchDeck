import SwiftUI
import TouchDeckKit

/// Ein Zustand seit diesem Zeitpunkt; er gilt bis zum nächsten Punkt.
struct HAPunkt: Equatable, Sendable {
    var zeit: Date
    var wert: String

    /// Zustände, bei denen der Verlauf hervorgehoben wird.
    static let aktiv: Set<String> = ["on", "open", "opening", "unlocked", "home", "playing"]
    static let unbekannt: Set<String> = ["unavailable", "unknown", ""]
}

enum HAVerlauf {
    static let zeitraum: TimeInterval = 24 * 3600

    /// Aus der Antwort von `history/history_during_period` (Kurzform: `s` Zustand, `lu` Zeit in Sekunden).
    static func lesen(_ liste: [Any]) -> [HAPunkt] {
        liste.compactMap {
            guard let o = $0 as? [String: Any], let wert = o["s"] as? String,
                  let zeit = (o["lu"] ?? o["lc"]) as? Double else { return nil }
            return HAPunkt(zeit: Date(timeIntervalSince1970: zeit), wert: wert)
        }
    }

    /// Hängt an und wirft weg, was vor dem Zeitraum nicht mehr gilt.
    static func anhaengen(_ punkt: HAPunkt, an punkte: inout [HAPunkt]) {
        punkte.append(punkt)
        let beginn = punkt.zeit.addingTimeInterval(-zeitraum)
        while punkte.count > 1 && punkte[1].zeit < beginn { punkte.removeFirst() }
    }

    /// Abschnitte, die im Fach `i` gegolten haben, mit ihrer Dauer. Vor dem ersten Punkt ist nichts bekannt.
    private static func faecher(_ punkte: [HAPunkt], bis: Date, anzahl: Int) -> [[(wert: String, dauer: Double)]] {
        var ergebnis = [[(wert: String, dauer: Double)]](repeating: [], count: anzahl)
        let von = bis.addingTimeInterval(-zeitraum), breite = zeitraum / Double(anzahl)
        for (i, p) in punkte.enumerated() {
            let a = max(p.zeit.timeIntervalSince(von), 0)
            let e = min((i + 1 < punkte.count ? punkte[i + 1].zeit : bis).timeIntervalSince(von), zeitraum)
            guard e > a else { continue }
            for f in Int(a / breite)...min(Int(e / breite), anzahl - 1) {
                let dauer = min(e, Double(f + 1) * breite) - max(a, Double(f) * breite)
                if dauer > 0.5 { ergebnis[f].append((p.wert, dauer)) }
            }
        }
        return ergebnis
    }

    /// Zeitgewichtetes Mittel je Fach; `nil`, wo kein Wert bekannt ist.
    static func zahlen(_ punkte: [HAPunkt], bis: Date, anzahl: Int) -> [Double?] {
        faecher(punkte, bis: bis, anzahl: anzahl).map { teile in
            var summe = 0.0, dauer = 0.0
            for t in teile {
                if let z = Double(t.wert) { summe += z * t.dauer; dauer += t.dauer }
            }
            return dauer > 0 ? summe / dauer : nil
        }
    }

    /// Je Fach: war der Zustand irgendwann aktiv? Auch ein kurzes Öffnen bleibt so sichtbar.
    static func zustaende(_ punkte: [HAPunkt], bis: Date, anzahl: Int) -> [Bool?] {
        faecher(punkte, bis: bis, anzahl: anzahl).map { teile in
            let bekannt = teile.filter { !HAPunkt.unbekannt.contains($0.wert) }
            return bekannt.isEmpty ? nil : bekannt.contains { HAPunkt.aktiv.contains($0.wert) }
        }
    }
}

/// Die letzten 24 Stunden blass hinter der Kachel: Zahlen als Fläche, Zustände als Balken.
struct HAVerlaufBild: View {
    var punkte: [HAPunkt]
    var farbe: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { zeit in
            Canvas { g, groesse in
                let anzahl = 96, breite = groesse.width / CGFloat(anzahl)
                let zahlen = HAVerlauf.zahlen(punkte, bis: zeit.date, anzahl: anzahl)
                if let tief = zahlen.compactMap({ $0 }).min(), let hoch = zahlen.compactMap({ $0 }).max() {
                    var flaeche = Path(), linie = Path(), offen = false
                    for (i, z) in zahlen.enumerated() {
                        guard let z else { offen = false; continue }
                        let anteil = hoch > tief ? (z - tief) / (hoch - tief) : 0.5
                        let y = groesse.height * (0.9 - 0.65 * anteil), x = CGFloat(i) * breite
                        if offen { linie.addLine(to: CGPoint(x: x, y: y)) } else { linie.move(to: CGPoint(x: x, y: y)) }
                        linie.addLine(to: CGPoint(x: x + breite, y: y))
                        flaeche.addRect(CGRect(x: x, y: y, width: breite, height: groesse.height - y))
                        offen = true
                    }
                    g.fill(flaeche, with: .color(farbe.opacity(0.08)))
                    g.stroke(linie, with: .color(farbe.opacity(0.22)), lineWidth: 1)
                } else {
                    var aktiv = Path(), ruhe = Path()
                    for (i, z) in HAVerlauf.zustaende(punkte, bis: zeit.date, anzahl: anzahl).enumerated() {
                        guard let z else { continue }
                        let x = CGFloat(i) * breite, h = groesse.height * (z ? 0.75 : 0.05)
                        let r = CGRect(x: x, y: groesse.height - h, width: breite, height: h)
                        if z { aktiv.addRect(r) } else { ruhe.addRect(r) }
                    }
                    g.fill(aktiv, with: .color(Theme.orange.opacity(0.14)))
                    g.fill(ruhe, with: .color(Theme.gruen.opacity(0.22)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
