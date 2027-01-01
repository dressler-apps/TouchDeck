import Foundation

/// Eine der 25 Tasten rechts.
struct Taste: Codable, Equatable {
    /// Art der Taste als Kennung, offen für Plugins. Eine unbekannte Art bleibt beim Speichern erhalten.
    struct Art: RawRepresentable, Hashable, Sendable, Codable {
        let rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }

        static let programm = Art(rawValue: "programm"), datei = Art(rawValue: "datei"), adresse = Art(rawValue: "adresse")
        static let ordner = Art(rawValue: "ordner"), zurueck = Art(rawValue: "zurueck")
        static let seiteVor = Art(rawValue: "seiteVor"), seiteZurueck = Art(rawValue: "seiteZurueck")
        static let spotify = Art(rawValue: "spotify"), medien = Art(rawValue: "medien"), kuerzel = Art(rawValue: "kuerzel")
        static let text = Art(rawValue: "text"), mehrfach = Art(rawValue: "mehrfach"), pause = Art(rawValue: "pause")
        static let ha = Art(rawValue: "ha"), sq = Art(rawValue: "sq"), layout = Art(rawValue: "layout")
        static let haGruppe = Art(rawValue: "haGruppe"), thermostat = Art(rawValue: "thermostat")
    }

    var art: Art
    var titel: String?
    /// Eigenes Symbol (Bilddatei), ersetzt das übliche.
    var bild: String?
    /// Pfad (Programm, Datei), Webadresse, Entität, Spotify- oder Medienaktion, Text oder Pause in Sekunden.
    var ziel: String?
    /// Inhalt eines Ordners, Schlüssel wie bei den Seiten.
    var tasten: Tastenfeld?
    var kuerzel: Kuerzel?
    var sq: SQTaste?
    /// Home Assistant: „on“, „off“ oder „toggle“; ohne Angabe Umschalten bzw. Auslösen.
    var befehl: String?
    /// Solltemperatur: in einem Sequenzschritt, beim Thermostat die feste Temperatur beim Halten.
    var grad: Double?
    /// Thermostat: Schrittweite beim Antippen.
    var stufe: Double?
    /// Geräte einer Gruppe.
    var ziele: [String]?
    /// Selbst gewähltes Zeichen: Name eines SF Symbols oder „mdi:…“ / „si:…“ (siehe `Symbole`).
    var zeichen: String?
    /// Farbe des Zeichens als RGB; ohne Angabe die übliche.
    var zeichenfarbe: Int?
    /// Spotify-Playlist als URI.
    var playlist: String?
    /// Schritte einer Mehrfachaktion.
    var schritte: [Taste]?
    /// Herkunft aus der Bibliothek.
    var vorlage: String?
    /// Eigene Einstellungen eines Plugins.
    var werte: [String: String]?

    static func medien(_ aktion: MedienAktion) -> Taste { Taste(art: .medien, ziel: aktion.rawValue) }

    /// Beschreibung in der Liste einer Mehrfachaktion.
    var kurz: String {
        switch art {
        case .programm: "Programm: \(titel ?? "")"
        case .datei: "Öffnen: \(titel ?? "")"
        case .adresse: "Webseite: \(ziel ?? "")"
        case .medien: "Medien: \(ziel.flatMap(MedienAktion.init)?.name ?? "?")"
        case .kuerzel: "Tastenkürzel: \(kuerzel?.name ?? "?")"
        case .text: "Text: \((ziel ?? "").replacingOccurrences(of: "\n", with: " ↩ "))"
        case .pause: "Pause: \(ziel ?? "1") s"
        case .ha:
            if let grad { "\(titel ?? ziel ?? "?"): \(Temperatur.text(grad)) °C" }
            else { "\(titel ?? ziel ?? "?"): \(befehl == "on" ? "an" : befehl == "off" ? "aus" : "umschalten / auslösen")" }
        case .sq: "SQ: \(sq?.kurz ?? "?")"
        case .layout: "Layout: \(titel ?? "?")"
        default:
            if let p = Verzeichnis.taste(art.rawValue) { p.art.name + ": " + (titel ?? ziel ?? "?") } else { art.rawValue }
        }
    }
}

/// Belegte Plätze "0"…"24", zeilenweise von oben links.
typealias Tastenfeld = [String: Taste]

enum Tastenplan {
    static let spalten = 5
    static let anzahl = 25

    /// Schlüssel eines Platzes. Die ersten 5 × 5 wie bisher, alles darüber hinaus eigene Nummern,
    /// damit sich beim Ändern der Feldgröße nichts verschiebt.
    static func platz(_ zeile: Int, _ spalte: Int) -> Int {
        zeile < spalten && spalte < spalten ? zeile * spalten + spalte : 1000 + zeile * 100 + spalte
    }

    /// Die Belegung eines Ordners (`ordner` = Plätze der Ordnertasten von außen nach innen).
    static func feld(_ seiten: [Tastenfeld], seite: Int, ordner: [Int]) -> Tastenfeld {
        var feld = seiten.indices.contains(seite) ? seiten[seite] : [:]
        for platz in ordner { feld = feld[String(platz)]?.tasten ?? [:] }
        return feld
    }

    static func aendern(_ seiten: inout [Tastenfeld], seite: Int, ordner: [Int], _ aenderung: (inout Tastenfeld) -> Void) {
        guard seiten.indices.contains(seite) else { return }
        func hinein(_ feld: inout Tastenfeld, _ rest: ArraySlice<Int>) {
            guard let platz = rest.first else { return aenderung(&feld) }
            guard var taste = feld[String(platz)], taste.art == .ordner else { return }
            var inhalt = taste.tasten ?? [:]
            hinein(&inhalt, rest.dropFirst())
            taste.tasten = inhalt
            feld[String(platz)] = taste
        }
        hinein(&seiten[seite], ordner[...])
    }

    /// Ordner enthalten oben links immer die Taste zurück.
    static func neuerOrdner(_ titel: String) -> Taste {
        Taste(art: .ordner, titel: titel, tasten: ["0": Taste(art: .zurueck)])
    }

    /// "beispiel.de" wird zu "https://beispiel.de".
    static func adresse(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.contains(":") { t = "https://" + t }
        return URL(string: t)
    }

    /// Nur Programme, die jeder Mac mitbringt.
    static let standard: [Tastenfeld] = {
        func programm(_ titel: String, _ pfad: String) -> Taste { Taste(art: .programm, titel: titel, ziel: pfad) }
        let feld: Tastenfeld = [
            "0": programm("Safari", "/Applications/Safari.app"),
            "1": programm("Mail", "/System/Applications/Mail.app"),
            "2": programm("Kalender", "/System/Applications/Calendar.app"),
            "3": programm("Notizen", "/System/Applications/Notes.app"),
            "4": programm("Musik", "/System/Applications/Music.app"),
            "20": neuerOrdner("Home"),
            "21": neuerOrdner("Werkzeuge"),
            "23": Taste(art: .seiteZurueck),
            "24": Taste(art: .seiteVor),
        ]
        return [feld]
    }()
}

extension Taste {
    /// Lautstärketasten des Mac: Antippen wie bisher, Halten öffnet den Regler.
    var macLautstaerke: Bool { art == .medien && ["stumm", "leiser", "lauter"].contains(ziel) }
}
