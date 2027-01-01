import SwiftUI

extension EnvironmentValues {
    /// Kennung des Bausteins, in dem eine Ansicht liegt.
}

struct KachelView: View {
    var kachel: Kachel
    @Environment(\.moduleAus) private var aus

    var body: some View {
        if let modul = Modul(kachel.typ), aus.contains(modul) {
            ModulAus(modul: modul)
        } else {
            inhalt.modifier(Antippen(kachel: kachel))
        }
    }

    @ViewBuilder private var inhalt: some View {
        switch kachel.typ {
        case .sensor: SensorKachel(kachel: kachel)
        case .laufwerke: LaufwerkeKachel(kachel: kachel)
        case .wetter: WetterKachel(allgemein: kachel.darstellung == "allgemein")
        case .tasten: TastenfeldView(kachel: kachel)
        case .einzeltaste: EinzeltasteView()
        case .akku: AkkuKachel(kachel: kachel)
        case .ton: TonKachel(kachel: kachel)
        case .zwischenablage: ZwischenablageKachel(kachel: kachel)
        case .programme: ProgrammeKachel(kachel: kachel)
        case .timemachine: TimeMachineKachel(kachel: kachel)
        case .downloads: DownloadsKachel(kachel: kachel)
        case .regenradar: RegenradarKachel(kachel: kachel)
        case .luft: LuftKachel(kachel: kachel)
        case .spotify: SpotifyKachel(kachel: kachel)
        case .haWert: HAKachel(kachel: kachel)
        case .uhr: UhrKachel(kachel: kachel)
        case .sqFader: FaderKachel(kachel: kachel)
        case .sqBridge: MeterbridgeKachel(kachel: kachel)
        case .sqAnsicht: AnsichtKachel(kachel: kachel)
        case .sqBank: FaderbankKachel(kachel: kachel)
        case .sqFXWahl: FXWahlKachel(kachel: kachel)
        case .sqFX: FXKachel()
        case .sqKachel: SQKachel(kachel: kachel)
        case .sqSoftKeys: SoftKeyKachel(kachel: kachel)
        case .sqSzenen: SzenenKachel()
        case .sqPlayer: PlayerKachel(multitrack: false)
        case .sqMehrspur: PlayerKachel(multitrack: true)
        default: PluginKachel(kachel: kachel)
        }
    }
}

private struct ModulAus: View {
    @Environment(\.u) private var u
    var modul: Modul

    var body: some View {
        Glas {
            Text("\(modul.name)\nist ausgeschaltet").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct SensorKachel: View {
    @Environment(\.u) private var u
    @Environment(Messwerte.self) private var messwerte
    var kachel: Kachel

    var body: some View {
        let haupt = messwerte.werte[kachel.haupt ?? ""]
        let zweit = messwerte.werte[kachel.zweit ?? ""]
        let farbe = Theme.farbe(kachel.farbe)
        Glas {
            VStack(alignment: .leading, spacing: 0) {
                Ueberschrift(text: kachel.titel ?? "Sensor")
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
                    Text(zweit?.zweitText ?? (haupt == nil ? "nicht verbunden" : (kachel.zweit ?? "").isEmpty ? " " : "–"))
                }
                .schrift(u, 1.8)
                .foregroundStyle(zweit?.farbe ?? Theme.gedimmt)
                .lineLimit(1)
                .padding(.bottom, 0.5 * u)
                Verlauf(haupt: messwerte.verlauf(kachel.haupt ?? ""), zweit: messwerte.verlauf(kachel.zweit ?? ""),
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
        Canvas { ctx, g in
            // Neuester Wert rechts; die Kurve wächst nach links, bis der Zeitraum gefüllt ist.
            func punkte(_ werte: [Double]) -> [CGPoint] {
                werte.enumerated().map {
                    CGPoint(x: g.width * (1 - Double(werte.count - 1 - $0.offset) / Double(Messwerte.laenge - 1)),
                            y: g.height * (1 - min(max($0.element, 0), 1)))
                }
            }
            if haupt.count > 1 {
                let p = punkte(haupt)
                var linie = Path()
                linie.addLines(p)
                var flaeche = linie
                flaeche.addLine(to: CGPoint(x: g.width, y: g.height))
                flaeche.addLine(to: CGPoint(x: p[0].x, y: g.height))
                flaeche.closeSubpath()
                ctx.fill(flaeche, with: .color(farbe.opacity(0.16)))
                ctx.stroke(linie, with: .color(farbe), style: StrokeStyle(lineWidth: max(g.height / 40, 1.2), lineJoin: .round))
            }
            if zweit.count > 1 {
                var linie = Path()
                linie.addLines(punkte(zweit))
                ctx.stroke(linie, with: .color(zweitFarbe), style: StrokeStyle(lineWidth: max(g.height / 55, 1), dash: [5, 4]))
            }
        }
    }
}

struct LaufwerkeKachel: View {
    @Environment(\.u) private var u
    @Environment(Messwerte.self) private var messwerte
    var kachel: Kachel

    var body: some View {
        let pfade = Array((kachel.laufwerke ?? []).prefix(2))
        Glas {
            VStack(spacing: 0.6 * u) {
                Ueberschrift(text: kachel.titel ?? "Speicher").frame(maxWidth: .infinity, alignment: .leading)
                // Die Ringe richten sich nach dem Platz unter der Überschrift, damit nichts herausragt.
                GeometryReader { g in
                    let breite = g.size.width / CGFloat(max(pfade.count, 1)) / u - 0.6
                    let hoehe = g.size.height / u
                    // Lese- und Schreibrate nur, wenn darüber noch ein lesbarer Ring bleibt.
                    let raten = hoehe >= 10.5
                    let ring = max(0, min(11.5, breite, raten ? hoehe - 4.6 : hoehe))
                    HStack(spacing: 0) {
                        ForEach(pfade, id: \.self) { pfad in
                            laufwerk(messwerte.laufwerke[pfad], name: (pfad as NSString).lastPathComponent, ring: ring, raten: raten)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
            }
        }
    }

    private func laufwerk(_ d: Messwerte.Laufwerk?, name: String, ring: CGFloat, raten: Bool) -> some View {
        let farbe = (d?.fuellstand ?? 0) > 0.8 ? Theme.orange : Theme.cyan
        let mass = ring / 11.5
        return VStack(spacing: 0.4 * u) {
            Ring(anteil: d?.fuellstand ?? 0, farbe: farbe, durchmesser: ring) {
                VStack(spacing: 0) {
                    Text(d.map { "\(Int(($0.fuellstand * 100).rounded()))%" } ?? "–").schrift(u, max(1.4, 2.4 * mass), .bold)
                    Text(d?.name ?? name).schrift(u, max(0.9, 1.2 * mass)).foregroundStyle(Theme.einheit)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width: 0.65 * ring * u)
                }
            }
            if raten {
                VStack(spacing: 0) {
                    if let d {
                        Text("▼ \(Messwerte.rate(d.lesen))").foregroundStyle(Theme.cyan)
                        Text("▲ \(Messwerte.rate(d.schreiben))").foregroundStyle(Theme.pink)
                    } else {
                        Text("nicht\nverbunden").foregroundStyle(Theme.gedimmt).multilineTextAlignment(.center)
                    }
                }
                .schrift(u, 1.6)
                .lineLimit(d == nil ? 2 : 1)
            }
        }
    }
}

struct UhrKachel: View {
    @Environment(\.u) private var u
    var kachel: Kachel

    var body: some View {
        Glas(ausrichtung: .center) {
            TimelineView(.everyMinute) { t in
                VStack(spacing: 0.5 * u) {
                    Text(t.date, format: .dateTime.hour().minute()).schrift(u, 6, .bold)
                    Text(t.date, format: .dateTime.weekday(.abbreviated).day().month())
                        .schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
        }
    }
}
