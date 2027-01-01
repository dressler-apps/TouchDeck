import SwiftUI
import TouchDeckKit

struct ClaudeKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    let kanal: Kanal

    var body: some View {
        let claude = kanal.lesen(ClaudeZustand.self) ?? ClaudeZustand()
        return Glas {
            // In kleinen Kacheln schrumpft der Inhalt mit, statt oben und unten hinauszuragen.
            GeometryReader { g in
                let klein = min(u, g.size.height / Self.bedarf)
                ClaudeInhalt(titel: daten.titel ?? "Claude", claude: claude)
                    .environment(\.u, klein)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            }
        }
        .task { await kanal.zuschauen() }
    }

    /// Höhe von Titel, Session und Woche in Vielfachen von `u`.
    static let bedarf: CGFloat = 17
}

private struct ClaudeInhalt: View {
    @Environment(\.u) private var u
    var titel: String
    var claude: ClaudeZustand

    var body: some View {
        TimelineView(.everyMinute) { t in
            VStack(alignment: .leading, spacing: 0) {
                Ueberschrift(text: titel)
                Spacer(minLength: 0)
                if let stand = claude.stand {
                    zeile("Session", stand.session, t.date)
                    Spacer(minLength: 0)
                    zeile("Woche", stand.woche, t.date)
                } else {
                    Text("–").schrift(u, 6, .bold)
                    Text(claude.meldung).schrift(u, 1.8).foregroundStyle(Theme.gedimmt).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func zeile(_ name: String, _ grenze: ClaudeStand.Grenze?, _ jetzt: Date) -> some View {
        let anteil = min(max((grenze?.prozent ?? 0) / 100, 0), 1)
        return VStack(spacing: 0.4 * u) {
            HStack(alignment: .firstTextBaseline) {
                Text(grenze.map { "\(Int($0.prozent.rounded()))%" } ?? "–").schrift(u, 2.6, .bold)
                Spacer()
                Text(name).schrift(u, 1.7).foregroundStyle(Theme.gedimmt)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.09)
                    (anteil >= 0.9 ? Theme.rot : Theme.claude).frame(width: g.size.width * anteil)
                    Text(grenze?.zuruecksetzen.map { ClaudeStand.restzeit(bis: $0, ab: jetzt) } ?? "–")
                        .schrift(u, 2, .bold)
                        .shadow(color: .black.opacity(0.6), radius: 0.3 * u)
                        .frame(maxWidth: .infinity)
                }
                .clipShape(RoundedRectangle(cornerRadius: 0.8 * u))
            }
            .frame(height: 3.3 * u)
        }
        .lineLimit(1)
    }
}
