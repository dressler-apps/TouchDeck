import SwiftUI
import TouchDeckKit

struct FritzKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    let kanal: Kanal

    var body: some View {
        let box = kanal.lesen(FritzZustand.self) ?? FritzZustand()
        Glas {
            GeometryReader { g in
                FritzInhalt(titel: daten.titel ?? "FRITZ!Box", box: box)
                    // Alle Maße hängen an `u`; so wächst die Schrift mit der Kachel.
                    .environment(\.u, u * Self.vergroesserung(g.size, u))
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
        .task { await kanal.zuschauen() }
    }

    /// Faktor für die Schrift: 1 bei der üblichen Größe, mehr in großen und etwas weniger in kleinen Kacheln.
    static func vergroesserung(_ flaeche: CGSize, _ u: CGFloat) -> CGFloat {
        guard u > 0 else { return 1 }
        return min(max(min(flaeche.width / (48 * u), flaeche.height / (26 * u)), 0.8), 2)
    }
}

/// Inhalt der Kachel. Reicht die Höhe nicht, fällt das Unwichtigste weg, statt dass die Schrift schrumpft.
private struct FritzInhalt: View {
    @Environment(\.u) private var u
    var titel: String
    var box: FritzZustand

    private struct Zeile {
        var name: String
        var wert: String
    }

    var body: some View {
        if let stand = box.stand {
            let zeilen = zeilen(stand)
            ViewThatFits(in: .vertical) {
                aufbau(stand, zeilen, verlauf: true)
                aufbau(stand, zeilen, verlauf: false)
                aufbau(stand, Array(zeilen.prefix(1)), verlauf: false)
            }
        } else {
            VStack(spacing: 0.8 * u) {
                Ueberschrift(text: titel)
                Text(box.meldung.isEmpty ? "frage ab …" : box.meldung)
                    .schrift(u, 2).foregroundStyle(Theme.gedimmt).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func aufbau(_ s: FritzStand, _ zeilen: [Zeile], verlauf: Bool) -> some View {
        VStack(spacing: 0.8 * u) {
            Ueberschrift(text: titel)
            kopf(s)
            HStack(spacing: 2.4 * u) {
                richtung("arrow.down", "Download", s.runter, FritzText.auslastung(s.runter, tarif: box.tarifRunter, leitung: s.leitungRunter), Theme.cyan)
                richtung("arrow.up", "Upload", s.rauf, FritzText.auslastung(s.rauf, tarif: box.tarifRauf, leitung: s.leitungRauf), Theme.violett)
            }
            if verlauf {
                FritzVerlauf(punkte: box.verlauf).frame(minHeight: 2.5 * u, idealHeight: 2.5 * u, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            VStack(spacing: 0.3 * u) {
                ForEach(zeilen, id: \.name) { zeile($0) }
            }
        }
    }

    private func zeilen(_ s: FritzStand) -> [Zeile] {
        var liste: [Zeile] = []
        if let dauer = s.dauer { liste.append(Zeile(name: "Verbunden seit", wert: FritzText.dauer(dauer))) }
        if let g = box.geraet { liste.append(Zeile(name: "Box läuft seit", wert: FritzText.dauer(g.laufzeit))) }
        if let empfangen = s.empfangen, let gesendet = s.gesendet {
            liste.append(Zeile(name: "Datenmenge", wert: "↓ \(FritzText.menge(empfangen))  ↑ \(FritzText.menge(gesendet))"))
        }
        return liste
    }

    private func kopf(_ s: FritzStand) -> some View {
        HStack(spacing: 0.7 * u) {
            Image(systemName: s.verbunden ? "checkmark.circle.fill" : "xmark.octagon.fill")
            Text(s.verbunden ? "Verbunden" : s.leitungAktiv ? "Getrennt" : "Keine Leitung")
            Spacer(minLength: 0.5 * u)
            Text(FritzText.anschluss(art: s.art, version: box.geraet?.version)).foregroundStyle(Theme.gedimmt)
        }
        .schrift(u, 2.1, .bold).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(s.verbunden ? Theme.gruen : Theme.rot)
    }

    private func richtung(_ zeichen: String, _ name: String, _ rate: Double, _ anteil: Double?, _ farbe: Color) -> some View {
        VStack(spacing: 0.3 * u) {
            HStack(alignment: .firstTextBaseline, spacing: 0.5 * u) {
                Image(systemName: zeichen).schrift(u, 2, .bold).foregroundStyle(farbe)
                Text(FritzText.rate(rate)).schrift(u, 3.4, .bold).monospacedDigit()
                Text("Mbit/s").schrift(u, 1.7).foregroundStyle(Theme.gedimmt)
                Spacer(minLength: 0.3 * u)
                if let anteil { Text("\(Int((anteil * 100).rounded())) %").schrift(u, 2, .bold).monospacedDigit() }
            }
            .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
            if let anteil { leiste(anteil, farbe) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue("\(FritzText.rate(rate)) Mbit/s")
    }

    private func zeile(_ z: Zeile) -> some View {
        HStack {
            Text(z.name).foregroundStyle(Theme.gedimmt)
            Spacer(minLength: 0.5 * u)
            Text(z.wert).fontWeight(.semibold).monospacedDigit()
        }
        .schrift(u, 2).lineLimit(1).minimumScaleFactor(0.7)
        // Nur bei zu wenig Breite schrumpfen; fehlt Höhe, fällt etwas weg.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Ab 90 % wird der Balken orange: Dann bremst die Leitung.
    private func leiste(_ anteil: Double, _ farbe: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(anteil > 0.9 ? Theme.orange : farbe).frame(width: g.size.width * anteil)
            }
        }
        .frame(height: 0.9 * u)
    }
}

/// Raten der letzten Minuten; beide Linien teilen sich einen Maßstab bis zur höchsten Rate.
private struct FritzVerlauf: View {
    @Environment(\.u) private var u
    var punkte: [FritzZustand.Punkt]

    var body: some View {
        let hoechste = max(punkte.flatMap { [$0.runter, $0.rauf] }.max() ?? 0, 1)
        ZStack {
            linie(punkte.map { $0.runter / hoechste }, Theme.cyan)
            linie(punkte.map { $0.rauf / hoechste }, Theme.violett)
        }
        .accessibilityHidden(true)
    }

    private func linie(_ werte: [Double], _ farbe: Color) -> some View {
        GeometryReader { g in
            Path { pfad in
                guard werte.count > 1 else { return }
                for (i, wert) in werte.enumerated() {
                    let punkt = CGPoint(x: g.size.width * Double(i) / Double(werte.count - 1), y: g.size.height * (1 - wert))
                    if i == 0 { pfad.move(to: punkt) } else { pfad.addLine(to: punkt) }
                }
            }
            .stroke(farbe, style: StrokeStyle(lineWidth: 0.25 * u, lineCap: .round, lineJoin: .round))
        }
    }
}
