import SwiftUI
import TouchDeckKit

/// Was Spotify über die laufende Wiedergabe sagt, auch wenn sie auf einem anderen Gerät läuft.
struct Wiedergabe: Equatable, Sendable {
    var titel: String
    var interpret: String
    var album: String
    var jahr: String
    var geraet: String
    var spielt: Bool
    /// Sekunden.
    var position: Double
    var dauer: Double
    var stand = Date()
    /// Lautstärke des abspielenden Geräts, 0…100; `nil`, wenn es sich nicht regeln lässt.
    var lautstaerke: Int?
    /// Es spielt nicht dieser Mac, etwa eine Alexa.
    var fern = false

    /// Zwischen zwei Abfragen läuft die Zeit weiter.
    func position(_ jetzt: Date) -> Double {
        min(max(position + (spielt ? jetzt.timeIntervalSince(stand) : 0), 0), dauer)
    }

    /// Nur Optik: Vom Klang eines anderen Geräts weiß der Mac nichts. Aus Titel und Stelle entsteht ein
    /// Bild, das sich wie Musik bewegt, beim Pausieren stehen bleibt und nicht zum Takt gehört.
    static func nachempfunden(titel: String, stelle: Double, baender: Int = Tonspektrum.baender) -> [Float] {
        let saat = titel.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 100_003 }
        let schlag = stelle * Double(90 + saat % 50) / 60
        let puls = exp(-4 * (schlag - schlag.rounded(.down)))
        return (0..<baender).map { b in
            let lage = Double(b) / Double(max(baender - 1, 1))
            let phase = Double((saat + b * 7919) % 628) / 100
            let welle = 0.5 + 0.25 * sin(stelle * (2.1 + Double(b % 5) * 0.7) + phase) + 0.25 * sin(stelle * (5.3 + Double(b % 3)) + phase * 2.7)
            let huelle = 0.85 - 0.4 * lage
            return Float(min(max(huelle * (0.25 + 0.65 * welle) + 0.35 * puls * (1 - lage) * (1 - lage), 0.04), 1))
        }
    }

    static func zeit(_ sekunden: Double) -> String {
        let s = max(Int(sekunden), 0)
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// Antwort von `me/player`.
    static func lesen(_ antwort: Any?, jetzt: Date = Date(), mac: String = Host.current().localizedName ?? "") -> Wiedergabe? {
        guard let w = antwort as? [String: Any], let titel = w["item"] as? [String: Any],
              let name = titel["name"] as? String else { return nil }
        let album = titel["album"] as? [String: Any]
        let geraet = w["device"] as? [String: Any]
        return Wiedergabe(
            titel: name,
            interpret: (titel["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? "",
            album: album?["name"] as? String ?? "",
            jahr: String((album?["release_date"] as? String ?? "").prefix(4)),
            geraet: geraet?["name"] as? String ?? "",
            spielt: w["is_playing"] as? Bool == true,
            position: ((w["progress_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000,
            dauer: ((titel["duration_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000, stand: jetzt,
            lautstaerke: geraet?["supports_volume"] as? Bool == false ? nil : (geraet?["volume_percent"] as? NSNumber)?.intValue,
            fern: geraet.map { $0["type"] as? String != "Computer" || $0["name"] as? String != mac } ?? false)
    }
}

/// Rechts in der Spotify-Kachel, solange kein Bereich gewählt ist: Pegel, wenn der Ton auf diesem Mac läuft,
/// sonst die Angaben zur Wiedergabe.
struct SpotifyAnzeige: View {
    /// Ein Tipp auf das Gerät öffnet die Auswahl.
    var geraeteZeigen: (() -> Void)?
    @State private var hier = false

    var body: some View {
        // Titel, Album und Fortschritt immer; nur die Herkunft der Balken hängt davon ab, wo gespielt wird.
        LaeuftAnsicht(hier: hier, geraeteZeigen: geraeteZeigen)
        .task {
            while !Task.isCancelled {
                hier = Tonspektrum.aktuell.spotifyGibtTonAus
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct LaeuftAnsicht: View {
    /// Der Ton kommt aus diesem Mac: Die Balken folgen ihm dann wirklich.
    var hier: Bool
    var geraeteZeigen: (() -> Void)?
    @Environment(\.u) private var u
    @State private var lauf: Wiedergabe?
    @State private var danach: [SpotifyWeb.Eintrag] = []

    var body: some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 0.8 * u) {
                Label(lauf.map { $0.geraet.isEmpty ? "Spotify" : "Spielt auf " + $0.geraet } ?? (hier ? "Auf diesem Mac" : "Anderes Gerät"),
                      systemImage: "hifispeaker.fill")
                    .schrift(u, 1.6, .bold).foregroundStyle(Color(hex: 0x1ED760))
                    .padding(.vertical, 0.6 * u).contentShape(Rectangle())
                    .onTapGesture { geraeteZeigen?() }
                Text(lauf?.titel ?? Spotify.aktuell.titel).schrift(u, 3, .heavy).lineLimit(1).minimumScaleFactor(0.5)
                Text(lauf?.interpret ?? Spotify.aktuell.interpret).schrift(u, 2.2, .bold).lineLimit(1)
                if let lauf {
                    Text(lauf.album + (lauf.jahr.isEmpty ? "" : " · " + lauf.jahr))
                        .schrift(u, 1.7).foregroundStyle(Theme.gedimmt).lineLimit(1)
                    fortschritt(lauf)
                }
                if lauf != nil && !hier { mikrofonZeile }
                Spacer(minLength: 0)
                // Nur wenn dafür noch Platz ist.
                if let naechster = danach.first, g.size.height > 30 * u {
                    Text("Als Nächstes: " + naechster.name + (naechster.unter.isEmpty ? "" : " · " + naechster.unter))
                        .schrift(u, 1.6).foregroundStyle(Theme.gedimmt).lineLimit(1)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            // Die Balken liegen hinter der Schrift und nutzen die ganze Höhe.
            .shadow(color: .black.opacity(0.7), radius: 0.4 * u)
            .background(alignment: .bottom) {
                if hier {
                    TonspektrumAnsicht().opacity(0.5)
                } else if let lauf {
                    balken(lauf).opacity(0.5).allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, u)
        .task {
            let web = SpotifyWeb.aktuell
            while !Task.isCancelled {
                if web.angemeldet {
                    let neu = await web.wiedergabe(SpotifyWerte.clientID)
                    // Die Warteschlange ändert sich mit dem Titel.
                    if neu?.titel != lauf?.titel { danach = await web.warteschlange(SpotifyWerte.clientID) ?? [] }
                    lauf = neu
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @ViewBuilder private func balken(_ lauf: Wiedergabe) -> some View {
        if Mithoeren.aktuell.an && !Mithoeren.aktuell.verweigert && lauf.spielt {
            MithoerBalken()
        } else {
            // Angehalten bleibt die Stelle stehen, dann ändert sich auch nichts am Bild.
            Pegelbalken { Wiedergabe.nachempfunden(titel: lauf.titel, stelle: lauf.position(Date())) }
        }
    }

    /// Woher die Balken kommen, mit Schalter.
    private var mikrofonZeile: some View {
        let m = Mithoeren.aktuell
        return HStack(spacing: u) {
            Spacer(minLength: 0)
            if m.verweigert && m.an {
                knopf("Mikrofon nicht erlaubt ›", "mic.slash") { Wirt.freigabenZeigen() }
            } else if m.an {
                knopf((m.geraetName.isEmpty ? "Mikrofon" : m.geraetName) + " ›", "mic.fill") { m.wechseln() }
            } else {
                Text("Pegel nachempfunden").schrift(u, 1.2).foregroundStyle(Theme.gedimmt)
            }
            knopf(m.an ? "Aus" : "Mithören", m.an ? "xmark" : "mic") { m.schalten(!m.an) }
        }
    }

    private func knopf(_ text: String, _ symbol: String, _ tun: @escaping () -> Void) -> some View {
        Label(text, systemImage: symbol)
            .schrift(u, 1.5, .bold).lineLimit(1)
            .padding(.horizontal, 1.2 * u).padding(.vertical, 0.7 * u)
            .background(Capsule().fill(.white.opacity(0.10)))
            .contentShape(Capsule())
            .onTapGesture { if !Sperre.aktiv { tun() } }
    }

    private func fortschritt(_ lauf: Wiedergabe) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let stelle = lauf.position(t.date)
            VStack(spacing: 0.4 * u) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(Color(hex: 0x1ED760)).frame(width: g.size.width * (lauf.dauer > 0 ? stelle / lauf.dauer : 0))
                    }
                }
                .frame(height: 1.2 * u)
                HStack {
                    Text(Wiedergabe.zeit(stelle))
                    Spacer()
                    Text("−" + Wiedergabe.zeit(lauf.dauer - stelle))
                }
                .schrift(u, 1.6, .bold).monospacedDigit().foregroundStyle(Theme.gedimmt)
            }
        }
    }
}
