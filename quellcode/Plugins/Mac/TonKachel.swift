import SwiftUI
import TouchDeckKit

/// Lautstärke aller Tongeräte; Antippen des Namens macht das Gerät zum Standard.
/// Mit `darstellung == "regelbar"` fehlen Geräte, deren Lautstärke macOS nicht regeln kann.
struct TonKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    @State private var ton = Ton()

    var body: some View {
        let geraete = ton.geraete.filter { daten.darstellung != "regelbar" || $0.lautstaerke != nil }
        Glas(senkrecht: 1) {
            VStack(alignment: .leading, spacing: 0.3 * u) {
                Ueberschrift(text: daten.titel ?? "Ton")
                ScrollView {
                    VStack(alignment: .leading, spacing: 0.2 * u) {
                        ForEach([true, false], id: \.self) { ausgabe in
                            let gruppe = geraete.filter { $0.ausgabe == ausgabe }
                            if !gruppe.isEmpty {
                                Text(ausgabe ? "Ausgabe" : "Mikrofon").schrift(u, 1.3, .bold).foregroundStyle(Theme.gedimmt)
                                ForEach(gruppe) { zeile($0) }
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .task {
            while !Task.isCancelled {
                ton.auffrischen()
                // Zur vollen Sekunde, zusammen mit den anderen Werten (`Gleichtakt`).
                let jetzt = Date().timeIntervalSinceReferenceDate
                try? await Task.sleep(for: .seconds(jetzt.rounded(.up) - jetzt + 0.002))
            }
        }
    }

    /// Eine Zeile je Gerät: Name, Regler, Wert, Stumm.
    private func zeile(_ g: Tongeraet) -> some View {
        HStack(spacing: 0.8 * u) {
            wahl(g)
            if let wert = g.lautstaerke {
                Schieber(wert: wert, aktiv: g.stumm != true) { ton.lautstaerke(g, $0) }
                Text("\(Int((wert * 100).rounded()))").schrift(u, 1.5, .bold).frame(width: 3 * u, alignment: .trailing)
            } else {
                Text("nicht regelbar").schrift(u, 1.3).foregroundStyle(Theme.gedimmt).lineLimit(1)
            }
            // Der Platz bleibt auch ohne Stumm-Taste, damit die Regler untereinander stehen.
            Group {
                if let stumm = g.stumm {
                    Image(systemName: g.ausgabe ? (stumm ? "speaker.slash.fill" : "speaker.wave.2.fill") : (stumm ? "mic.slash.fill" : "mic.fill"))
                        .schrift(u, 1.8).foregroundStyle(stumm ? Theme.rot : Theme.text)
                        .frame(width: 3.6 * u, height: 3.2 * u).contentShape(Rectangle())
                        .onTapGesture { ton.stummschalten(g) }
                } else {
                    Color.clear
                }
            }
            .frame(width: 3.6 * u, height: 3.2 * u)
        }
        .frame(height: 3.2 * u)
    }

    /// Antippen macht das Gerät zum Standard.
    private func wahl(_ g: Tongeraet) -> some View {
        HStack(spacing: 0.6 * u) {
            Image(systemName: g.standard ? "largecircle.fill.circle" : "circle").schrift(u, 1.6)
                .foregroundStyle(g.standard ? Theme.cyan : Theme.gedimmt)
            Text(g.name).schrift(u, 1.5, g.standard ? .bold : .regular).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { ton.alsStandard(g) }
    }
}

/// Waagerechter Regler zum Ziehen.
private struct Schieber: View {
    @Environment(\.u) private var u
    var wert: Double
    var aktiv: Bool
    var setzen: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12)).frame(height: 1.2 * u)
                Capsule().fill(aktiv ? Theme.cyan : Theme.gedimmt).frame(width: g.size.width * wert, height: 1.2 * u)
                Circle().fill(.white).frame(width: 2.6 * u, height: 2.6 * u)
                    .offset(x: (g.size.width - 2.6 * u) * wert)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { setzen(Double($0.location.x / max(g.size.width, 1))) })
        }
        .frame(minWidth: 6 * u, maxWidth: 14 * u)
    }
}
