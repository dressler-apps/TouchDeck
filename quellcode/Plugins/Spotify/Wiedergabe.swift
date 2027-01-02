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
    var albumEintrag: SpotifyWeb.Eintrag?
    /// Woraus gespielt wird: Album, Playlist oder Künstler.
    var kontext: String?
    var titelURI: String?

    /// Ob sich für die Anzeige etwas geändert hat; die weiterlaufende Zeit allein zählt nicht.
    func gleich(_ neu: Wiedergabe) -> Bool {
        var (a, b) = (self, neu)
        let abstand = abs(a.position(neu.stand) - b.position)
        (a.position, a.stand, b.position, b.stand) = (0, .distantPast, 0, .distantPast)
        return a == b && abstand < 2
    }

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
            fern: geraet.map { $0["type"] as? String != "Computer" || $0["name"] as? String != mac } ?? false,
            albumEintrag: album.flatMap(SpotifyWeb.eintrag), kontext: (w["context"] as? [String: Any])?["uri"] as? String,
            titelURI: titel["uri"] as? String)
    }
}
