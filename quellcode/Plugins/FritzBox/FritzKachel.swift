import SwiftUI
import TouchDeckKit

struct FritzKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    let kanal: Kanal

    var body: some View {
        let box = kanal.lesen(FritzZustand.self) ?? FritzZustand()
        Glas {
            VStack(spacing: 0.9 * u) {
                Ueberschrift(text: daten.titel ?? "FRITZ!Box")
                if let stand = box.stand {
                    inhalt(stand, box)
                } else {
                    Text(box.meldung.isEmpty ? "frage ab …" : box.meldung)
                        .schrift(u, 1.7).foregroundStyle(Theme.gedimmt).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .minimumScaleFactor(0.6)
        }
        .task { await kanal.zuschauen() }
    }

    @ViewBuilder private func inhalt(_ s: FritzStand, _ box: FritzZustand) -> some View {
        kopf(s)
        richtung("arrow.down", "Download", s.runter, FritzText.auslastung(s.runter, tarif: box.tarifRunter, leitung: s.leitungRunter), Theme.cyan)
        richtung("arrow.up", "Upload", s.rauf, FritzText.auslastung(s.rauf, tarif: box.tarifRauf, leitung: s.leitungRauf), Theme.violett)
        FritzVerlauf(punkte: box.verlauf).frame(maxWidth: .infinity, maxHeight: .infinity)
        VStack(spacing: 0.3 * u) {
            if let dauer = s.dauer { zeile("Verbunden seit", FritzText.dauer(dauer)) }
            if let g = box.geraet {
                zeile("Box läuft seit", FritzText.dauer(g.laufzeit))
                if !g.version.isEmpty { zeile("FRITZ!OS", g.version) }
            }
            if let empfangen = s.empfangen, let gesendet = s.gesendet {
                zeile("Datenmenge", "↓ \(FritzText.menge(empfangen))  ↑ \(FritzText.menge(gesendet))")
            }
        }
    }

    private func kopf(_ s: FritzStand) -> some View {
        HStack(spacing: 0.7 * u) {
            Image(systemName: s.verbunden ? "checkmark.circle.fill" : "xmark.octagon.fill")
            Text(s.verbunden ? "Verbunden" : s.leitungAktiv ? "Getrennt" : "Keine Leitung")
            Spacer(minLength: 0.5 * u)
            if let art = s.art { Text(art).foregroundStyle(Theme.gedimmt) }
        }
        .schrift(u, 1.7, .bold).lineLimit(1)
        .foregroundStyle(s.verbunden ? Theme.gruen : Theme.rot)
    }

    private func richtung(_ zeichen: String, _ name: String, _ rate: Double, _ anteil: Double?, _ farbe: Color) -> some View {
        VStack(spacing: 0.3 * u) {
            HStack(alignment: .firstTextBaseline, spacing: 0.6 * u) {
                Image(systemName: zeichen).schrift(u, 1.5, .bold).foregroundStyle(farbe)
                Text(FritzText.rate(rate)).schrift(u, 2.6, .bold).monospacedDigit()
                Text("Mbit/s").schrift(u, 1.4).foregroundStyle(Theme.gedimmt)
                Spacer(minLength: 0.5 * u)
                if let anteil { Text("\(Int((anteil * 100).rounded())) %").schrift(u, 1.5, .bold).monospacedDigit() }
            }
            .lineLimit(1)
            if let anteil { leiste(anteil, farbe) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue("\(FritzText.rate(rate)) Mbit/s")
    }

    private func zeile(_ name: String, _ wert: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.gedimmt)
            Spacer(minLength: 0.5 * u)
            Text(wert).monospacedDigit()
        }
        .schrift(u, 1.4).lineLimit(1)
    }

    /// Ab 90 % wird der Balken orange: Dann bremst die Leitung.
    private func leiste(_ anteil: Double, _ farbe: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(anteil > 0.9 ? Theme.orange : farbe).frame(width: g.size.width * anteil)
            }
        }
        .frame(height: 0.8 * u)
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
