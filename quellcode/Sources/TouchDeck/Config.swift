import Foundation

/// Inhalt von config.json. Schlüssel sind bewusst deutsch, weil die Datei von Hand bearbeitet werden kann.
struct Config: Codable, Equatable {
    static let aktuelleVersion = 4

    var version = aktuelleVersion
    var animationen = true
    /// Fenster über anderen Programmen halten, wie das virtuelle Deck.
    var immerImVordergrund = true
    /// Das Fenster deckt die Menüleiste seines Bildschirms ab, mit Titelleiste.
    var ohneMenueleiste = false
    /// Das Deck fährt an diesem Rand ein, bis auf eine Lasche; `nil`: normales Fenster.
    var angeheftet: Bildschirmrand?
    /// Anordnungen der linken Seite und welche gerade gezeigt wird.
    var layouts: [Layout]
    var aktivesLayout = "" {
        didSet { if aktivesLayout != oldValue { aktiveSeite = 0 } }
    }
    /// Gezeigte Seite des Layouts, ab 0.
    var aktiveSeite = 0
    /// Selbst gesicherte Vorlagen.
    var vorlagen: [Layout] = []
    /// Bildschirm für Fenster und Touch; `nil`: noch nie gewählt, leer: beliebig.
    var bildschirm: String?
    /// Adresse von Home Assistant; das Token liegt daneben in einer eigenen Datei.
    /// Ausgeschaltete Module (`Modul`); leer: alle an.
    var ohneModule: [String] = []
    /// Globale Einstellungen je Plugin.
    var pluginWerte: [String: [String: String]] = [:]
    /// Frühere gemeinsame Tastenbelegung; gilt nur für Layouts ohne eigene.
    var seiten = Tastenplan.standard
    /// Gespeicherte Tasten und Module.
    var bibliothek: [Bibliothekseintrag] = []
    /// Auswahl: Sterne und zuletzt Gewähltes.
    var favoriten: [Zielverweis] = []
    var zuletzt: [Zielverweis] = []

    /// Die Tasten des gezeigten Layouts, eine oder mehrere Seiten.
    var tasten: [Tastenfeld] {
        get { layout.tasten ?? seiten }
        set { layoutAendern { $0.tasten = newValue } }
    }

    /// Die gezeigte Seite des Layouts: seine Module und Tasten sind die dieser Seite.
    var layout: Layout { grundLayout.blatt(aktiveSeite) }

    /// Das Layout mit allen Seiten.
    var grundLayout: Layout {
        layouts.first { $0.id == aktivesLayout } ?? layouts.first ?? Layout(name: "Leer")
    }

    /// Alle Kacheln des gezeigten Layouts.
    var kacheln: [Kachel] { layout.bausteine.map(\.kachel) }

    /// Was zu sehen sein kann: auch Ersatzmodule und das Ersatzlayout, damit deren Werte gelesen werden.
    var moeglicheKacheln: [Kachel] {
        (grundLayout.alleSeiten.flatMap(\.bausteine) + (grundLayout.gemeinsam ?? []) + (ersatzLayout?.blatt(0).bausteine ?? [])).flatMap { [$0.kachel] + [$0.ersatz].compactMap { $0 } }
    }

    private var ersatzLayout: Layout? { layouts.first { $0.id == layout.ohnePult && $0.id != layout.id } }

    /// Was zu sehen ist: ohne Mischpult ein anderes Layout, ausgefallene Kacheln durch ihren Ersatz.
    func angezeigt(pultFehlt: Bool, ausgefallen: Set<Kachel.Typ>) -> Layout {
        let basis = (pultFehlt && aktiveSeite == 0 ? ersatzLayout?.blatt(0) : nil) ?? layout
        return ausgefallen.isEmpty ? basis : basis.ohneAusgefallene { ausgefallen.contains($0) }
    }

    /// Arten, für die irgendwo ein Ersatz gewählt ist; nur nach ihnen wird gefragt.
    var artenMitErsatz: Set<Kachel.Typ> {
        var alle: [Baustein] = []
        for l in layouts {
            for seite in l.alleSeiten { alle += seite.bausteine }
            alle += l.gemeinsam ?? []
        }
        var arten: Set<Kachel.Typ> = []
        for b in alle where b.ersatz != nil || b.weicht == true { arten.insert(b.kachel.typ) }
        return arten
    }

    /// Ändert die gezeigte Seite (samt Name und Einstellungen des Layouts).
    mutating func layoutAendern(_ aendern: (inout Layout) -> Void) {
        let seite = aktiveSeite
        grundAendern { l in
            var blatt = l.blatt(seite)
            aendern(&blatt)
            l.blattSetzen(seite, blatt)
        }
    }

    /// Ändert das Layout als Ganzes, mit allen Seiten.
    mutating func grundAendern(_ aendern: (inout Layout) -> Void) {
        if let i = layouts.firstIndex(where: { $0.id == grundLayout.id }) { aendern(&layouts[i]) }
    }

    /// Frühere Fassung (Version 1): Profile mit drei Zeilen.
    struct Profil: Codable, Equatable {
        var name: String
        var zeilen: [[Kachel]]
    }

    static let standard = mitEigenenTasten(Config(layouts: ausProfilen([Profil(name: "Übersicht", zeilen: [
        [
            Kachel(typ: .sensor, titel: "CPU", haupt: "cpu.last", zweit: "cpu.temperatur", farbe: "cyan"),
            Kachel(typ: .sensor, titel: "GPU", haupt: "gpu.last", zweit: "gpu.temperatur", farbe: "violett"),
            Kachel(typ: .sensor, titel: "RAM", haupt: "ram.belegt", zweit: "ram.druck", farbe: "orange"),
            Kachel(typ: .sensor, titel: "Mac Strom", haupt: "mac.leistung", zweit: "mac.luefter", farbe: "pink"),
            Kachel(typ: .sensor, titel: "Netzwerk", haupt: "netz.empfang", zweit: "netz.senden", farbe: "gruen"),
            Kachel(typ: .laufwerke, titel: "Speicher", laufwerke: ["/"]),
        ],
        [Kachel(typ: .wetter)],
        [
            Kachel(typ: .uhr, titel: "Uhr"),
            Kachel(typ: .akku),
        ],
    ])])))

    /// Was eine neue Installation bekommt: nur das Standard-Layout, ohne Drohnenwetter.
    static var erststart: Config {
        var c = Config(layouts: [Layout.standardProfil()])
        c.seiten = c.layouts[0].tasten ?? c.seiten
        for modul in Modul.allCases where !Verzeichnis.grundstock.contains(modul.rawValue) { c.schalten(modul, false) }
        c.pluginWerte["wetter"] = ["ort": ortDerZeitzone(TimeZone.current.identifier), "drohne": "0"]
        return c
    }

    /// „Europe/Berlin“ → „Berlin“: ein brauchbarer Anfang für das Wetter, ohne nach dem Standort zu fragen.
    static func ortDerZeitzone(_ zone: String) -> String {
        let teile = zone.split(separator: "/")
        guard teile.count > 1, teile[0] != "Etc" else { return "" }
        return teile.last!.replacingOccurrences(of: "_", with: " ")
    }

    private static func mitEigenenTasten(_ config: Config) -> Config {
        var c = config
        for i in c.layouts.indices {
            c.layouts[i].tasten = c.seiten
            c.layouts[i] = c.layouts[i].mitGanzenSeiten()
        }
        return c
    }

    /// Feste Kennungen, damit die Standardanordnung bei jedem Start gleich ist.
    static func ausProfilen(_ profile: [Profil]) -> [Layout] {
        var layouts = profile.map { Layout(name: $0.name, bausteine: Raster.ausZeilen($0.zeilen) + [Raster.tastenfeld()]) }
        layouts += Verzeichnis.vorlagen.map(Layout.init)
        for i in layouts.indices {
            layouts[i].id = "layout-\(i + 1)"
            for j in layouts[i].bausteine.indices { layouts[i].bausteine[j].id = "baustein-\(i + 1)-\(j + 1)" }
        }
        return layouts
    }
}

extension Config {
    private enum AlteSchluessel: String, CodingKey { case profile, aktivesProfil, wetterOrt, wetterTage, flug, drohnenwetter, spotifyClientID, haAdresse, sqAdresse, vollbild }

    /// Bis 3.96 standen die Wettereinstellungen direkt in der Konfiguration.
    private static func altesWetter(_ decoder: Decoder) throws -> [String: String] {
        let c = try decoder.container(keyedBy: AlteSchluessel.self)
        var w: [String: String] = [:]
        w["ort"] = try c.decodeIfPresent(String.self, forKey: .wetterOrt)
        w["tage"] = try c.decodeIfPresent(Int.self, forKey: .wetterTage).map(String.init)
        for (name, wert) in try c.decodeIfPresent([String: Double].self, forKey: .flug) ?? [:] { w[name] = String(wert) }
        if try c.decodeIfPresent(Bool.self, forKey: .drohnenwetter) == false { w["drohne"] = "0" }
        return w
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        guard version <= Self.aktuelleVersion else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c,
                debugDescription: "Version \(version) ist neuer als diese App (\(Self.aktuelleVersion))")
        }
        animationen = try c.decodeIfPresent(Bool.self, forKey: .animationen) ?? true
        immerImVordergrund = try c.decodeIfPresent(Bool.self, forKey: .immerImVordergrund) ?? true

        ohneMenueleiste = try c.decodeIfPresent(Bool.self, forKey: .ohneMenueleiste) ?? false
        // Bis 4.08 gab es zusätzlich ein Vollbild; wer es nutzte, bekommt die verdeckte Menüleiste.
        if try decoder.container(keyedBy: AlteSchluessel.self).decodeIfPresent(Bool.self, forKey: .vollbild) == true { ohneMenueleiste = true }
        angeheftet = try c.decodeIfPresent(Bildschirmrand.self, forKey: .angeheftet)
        aktivesLayout = try c.decodeIfPresent(String.self, forKey: .aktivesLayout) ?? ""
        vorlagen = try c.decodeIfPresent([Layout].self, forKey: .vorlagen) ?? []
        if let l = try c.decodeIfPresent([Layout].self, forKey: .layouts), !l.isEmpty {
            layouts = l
        } else {
            let alt = try decoder.container(keyedBy: AlteSchluessel.self)
            let profile = try alt.decode([Profil].self, forKey: .profile)
            let aktiv = try alt.decodeIfPresent(String.self, forKey: .aktivesProfil)
            layouts = Self.ausProfilen(profile)
            if let i = profile.firstIndex(where: { $0.name == aktiv }) { aktivesLayout = layouts[i].id }
        }
        version = Self.aktuelleVersion
        bildschirm = try c.decodeIfPresent(String.self, forKey: .bildschirm)
        ohneModule = try c.decodeIfPresent([String].self, forKey: .ohneModule) ?? []
        pluginWerte = try c.decodeIfPresent([String: [String: String]].self, forKey: .pluginWerte) ?? [:]
        if pluginWerte["wetter"] == nil, case let alt = try Self.altesWetter(decoder), !alt.isEmpty { pluginWerte["wetter"] = alt }
        let alte = try decoder.container(keyedBy: AlteSchluessel.self)
        if pluginWerte["spotify"] == nil, let id = try alte.decodeIfPresent(String.self, forKey: .spotifyClientID), !id.isEmpty {
            pluginWerte["spotify"] = ["clientID": id]
        }
        if pluginWerte["homeAssistant"] == nil, let adresse = try alte.decodeIfPresent(String.self, forKey: .haAdresse), !adresse.isEmpty {
            pluginWerte["homeAssistant"] = ["adresse": adresse]
        }
        if pluginWerte["sq"] == nil, let adresse = try alte.decodeIfPresent(String.self, forKey: .sqAdresse), !adresse.isEmpty {
            pluginWerte["sq"] = ["adresse": adresse]
        }
        seiten = try c.decodeIfPresent([Tastenfeld].self, forKey: .seiten) ?? Tastenplan.standard
        if seiten.isEmpty { seiten = [[:]] }
        // Bisher galten die Tasten für alle: Jedes Layout bekommt davon seine eigene Kopie.
        for i in layouts.indices where layouts[i].tasten == nil { layouts[i].tasten = seiten }
        layouts = layouts.map { $0.mitGanzenSeiten() }
        vorlagen = vorlagen.map { $0.mitGanzenSeiten() }
        aktiveSeite = try c.decodeIfPresent(Int.self, forKey: .aktiveSeite) ?? 0
        bibliothek = try c.decodeIfPresent([Bibliothekseintrag].self, forKey: .bibliothek) ?? []
        favoriten = try c.decodeIfPresent([Zielverweis].self, forKey: .favoriten) ?? []
        zuletzt = try c.decodeIfPresent([Zielverweis].self, forKey: .zuletzt) ?? []
    }
}

struct Kachel: Codable, Equatable {
    /// Art der Kachel als Kennung, offen für Plugins. Eine unbekannte Art bleibt beim Speichern erhalten.
    struct Typ: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
        let rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }
        init(_ rawValue: String) { self.rawValue = rawValue }
        init(stringLiteral: String) { rawValue = stringLiteral }

        var brauchtPult: Bool { Verzeichnis.kachel(self)?.brauchtGeraet == true }

        // Die fest eingebauten Arten; Plugins melden ihre selbst an.
        static let sensor: Typ = "sensor"
        static let laufwerke: Typ = "laufwerke"
        static let wetter: Typ = "wetter"
        static let termin: Typ = "termin"
        static let haWert: Typ = "haWert"
        static let uhr: Typ = "uhr"
        static let kalender: Typ = "kalender"
        static let tasten: Typ = "tasten"
        static let akku: Typ = "akku"
        static let ton: Typ = "ton"
        static let einzeltaste: Typ = "einzeltaste"
        static let timer: Typ = "timer"
        static let countdown: Typ = "countdown"
        static let zwischenablage: Typ = "zwischenablage"
        static let programme: Typ = "programme"
        static let timemachine: Typ = "timemachine"
        static let downloads: Typ = "downloads"
        static let regenradar: Typ = "regenradar"
        static let luft: Typ = "luft"
        static let abfahrten: Typ = "abfahrten"
        static let spotify: Typ = "spotify"
    }

    var typ: Typ
    /// Kachelbreite 1×, 2× oder 3×.
    var breite: Int = 1
    var titel: String?
    var haupt: String?
    var zweit: String?
    var farbe: String?
    var laufwerke: [String]?
    var entitaet: String?
    /// Countdown: Zieltag als JJJJ-MM-TT.
    var datum: String?
    /// Backup-Status: Pfad der Statusdatei; ohne Angabe die von DTBackup.
    var datei: String?
    /// Abfahrten: Kennung der Haltestelle bei Transitous.
    var haltestelle: String?
    /// Abfahrten: Verbindungen zu diesem Ort (Haltestelle oder „Breite,Länge“) und sein Name.
    var ziel: String?
    var zielName: String?
    /// Abfahrten: zur Restzeit auch die Uhrzeit.
    var uhrzeit: Bool?
    /// Spotify: gezeigte Reiter der Bibliothek; ohne Angabe alle, leer nur der Player.
    var reiter: [String]?
    /// Backup-Status und Time Machine: ab so vielen Tagen ohne Sicherung blinkt die Kachel; ohne Angabe 14, 0 nie.
    var warnTage: Int?
    /// HA-Wert: ring, zahl, status oder schalter; leer = automatisch.
    /// Wetter: „allgemein“ zeigt nie Flugampel, Kp-Wert und goldene Stunde.
    /// Timer: „pomodoro“. Countdown: „jaehrlich“.
    var darstellung: String?
    /// Einstellungen des Mischpults, aus der Zeit vor den Plugins an dieser Stelle.
    var sq: JSONWert?
    /// Termine und Monatsblatt: gewählte Kalender; ohne Angabe alle.
    var kalender: [String]?
    /// Tastenfeld: Spalten, Zeilen und erste gezeigte Zeile (0 = oben).
    var tastenSpalten: Int?
    var tastenZeilen: Int?
    var tastenAb: Int?
    /// Herkunft aus der Bibliothek.
    var vorlage: String?
    /// Ziel beim Antippen; ohne Angabe das zur Art passende, leer nichts.
    var oeffnet: String?
    /// Nur Einzeltaste: ihre Belegung; sie reist mit dem Baustein.
    var taste: Taste?
    /// Eigene Einstellungen eines Plugins.
    var werte: [String: String]?

    /// Relative Breite in der Zeile. Termin und Laufwerke sind wie im Entwurf etwas breiter.
    var gewicht: Double {
        let basis: Double = switch typ {
        case .termin: 1.7
        default: Verzeichnis.kachel(typ)?.gewicht ?? 1
        }
        return basis * Double(min(max(breite, 1), 3))
    }
}

extension Kachel {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        typ = try c.decode(Typ.self, forKey: .typ)
        breite = try c.decodeIfPresent(Int.self, forKey: .breite) ?? 1
        titel = try c.decodeIfPresent(String.self, forKey: .titel)
        haupt = try c.decodeIfPresent(String.self, forKey: .haupt)
        zweit = try c.decodeIfPresent(String.self, forKey: .zweit)
        farbe = try c.decodeIfPresent(String.self, forKey: .farbe)
        laufwerke = try c.decodeIfPresent([String].self, forKey: .laufwerke)
        entitaet = try c.decodeIfPresent(String.self, forKey: .entitaet)
        datum = try c.decodeIfPresent(String.self, forKey: .datum)
        datei = try c.decodeIfPresent(String.self, forKey: .datei)
        haltestelle = try c.decodeIfPresent(String.self, forKey: .haltestelle)
        ziel = try c.decodeIfPresent(String.self, forKey: .ziel)
        zielName = try c.decodeIfPresent(String.self, forKey: .zielName)
        uhrzeit = try c.decodeIfPresent(Bool.self, forKey: .uhrzeit)
        reiter = try c.decodeIfPresent([String].self, forKey: .reiter)
        warnTage = try c.decodeIfPresent(Int.self, forKey: .warnTage)
        darstellung = try c.decodeIfPresent(String.self, forKey: .darstellung)
        sq = try c.decodeIfPresent(JSONWert.self, forKey: .sq)
        kalender = try c.decodeIfPresent([String].self, forKey: .kalender)
        tastenSpalten = try c.decodeIfPresent(Int.self, forKey: .tastenSpalten)
        tastenZeilen = try c.decodeIfPresent(Int.self, forKey: .tastenZeilen)
        tastenAb = try c.decodeIfPresent(Int.self, forKey: .tastenAb)
        vorlage = try c.decodeIfPresent(String.self, forKey: .vorlage)
        oeffnet = try c.decodeIfPresent(String.self, forKey: .oeffnet)
        taste = try c.decodeIfPresent(Taste.self, forKey: .taste)
        werte = try c.decodeIfPresent([String: String].self, forKey: .werte)
    }
}
