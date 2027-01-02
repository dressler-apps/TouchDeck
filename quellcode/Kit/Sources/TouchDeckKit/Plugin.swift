import AppKit
import SwiftUI

// Regeln, damit gebaute Plugins weiterlaufen (Library Evolution ist an, siehe Kit/Package.swift):
// 1. Nichts Öffentliches entfernen, umbenennen oder in seiner Signatur ändern, auch nicht um Parameter mit Vorgabe.
// 2. Neue Angaben als `public var` mit Vorgabewert ergänzen, nicht als Parameter eines vorhandenen `init`.
// 3. Neue Einstiege als `open func` bzw. `open var` mit brauchbarer Vorgabe, dann `schnittstelle` erhöhen.
// `tools/abi.sh` prüft Regel 1 bei jedem Bau.

/// Abschnitt im Menü „+ Neu“ für allgemeine Kacheln; ohne Angabe steht die Art beim Plugin selbst.
public enum KachelGruppe: String, Sendable {
    case alltag, mac, draussen
}

extension EnvironmentValues {
    /// Kennung des Bausteins, in dem eine Kachel steckt; bleibt über Seitenwechsel gleich.
    @Entry public var bausteinID = ""
    /// Die Tasteneinstellungen gehören zu einem Schritt einer Sequenz.
    @Entry public var istSchritt = false
}

/// Ob eine Kachel durch eine andere ersetzt werden darf, wenn sie gerade nichts tun kann.
/// Jedes Plugin legt das für jede seiner Kachelarten fest.
public enum Ersatzregel: Sendable, Equatable {
    /// Noch nicht festgelegt; nur für ältere Plugins.
    case offen
    /// Nie, mit Begründung: etwa weil man die Kachel braucht, um etwas zu starten.
    case nie(String)
    /// Solange `ausgefallen(_:)` wahr ist. Der Text ist die Überschrift beim Bearbeiten, etwa „Ohne Internet“.
    case beiAusfall(String)
}

/// Eine Kachelart, die ein Plugin anbietet.
public struct KachelArt: Sendable {
    /// Steht so im Layout. Fremde Plugins setzen ein eigenes Kürzel davor („meins.wert“).
    public var typ: String
    /// Name im Menü „+ Neu“.
    public var name: String
    /// Größe beim Einfügen, in Rasterfeldern.
    public var breite: Int
    public var hoehe: Int
    public var titel: String?
    /// Ohne eigenes Ziehen oder Schalten: darauf darf man die Seite wechseln.
    public var wischbar: Bool
    /// Relative Breite in der Zeile.
    public var gewicht: Double
    /// Muss gesetzt werden, siehe `mit(_:)`.
    public var ersatz = Ersatzregel.offen

    public func mit(_ regel: Ersatzregel) -> KachelArt {
        var art = self
        art.ersatz = regel
        return art
    }
    public var gruppe: KachelGruppe?
    /// Vorgabefarbe, wenn beim Bearbeiten eine Farbe wählbar sein soll.
    public var farbe: String?
    /// Eigene Einstellungen einer frisch eingefügten Kachel.
    public var werte: [String: String]
    /// Steht im leeren Feld „Titel“; ohne Angabe „ohne“.
    public var titelHinweis: String?
    /// Für Angaben, die es noch nicht als eigenes Feld gibt.
    public var extras: [String: String] = [:]
    /// Ohne das Gerät des Plugins sinnlos; solche Kacheln kann ein Layout dann ersetzen.
    public var brauchtGeraet = false
    /// Nimmt beim Bearbeiten Tipps an, sobald die Kachel gewählt ist.
    public var bedienbarBeimBearbeiten = false

    public init(typ: String, name: String, breite: Int, hoehe: Int, titel: String? = nil, wischbar: Bool = true, gewicht: Double = 1,
                gruppe: KachelGruppe? = nil, farbe: String? = nil, werte: [String: String] = [:],
                titelHinweis: String? = nil) {
        self.titelHinweis = titelHinweis
        (self.typ, self.name, self.breite, self.hoehe) = (typ, name, breite, hoehe)
        (self.titel, self.wischbar, self.gewicht) = (titel, wischbar, gewicht)
        (self.gruppe, self.farbe, self.werte) = (gruppe, farbe, werte)
    }
}

/// Eine Tastenart, die ein Plugin anbietet; auch als Schritt einer Sequenz.
public struct TastenArt: Sendable {
    /// Steht so im Layout.
    public var typ: String
    /// Name im Menü der Tastenarten.
    public var name: String
    public var symbol: String
    /// Unter diesem Menüpunkt; ohne Angabe ein eigener. So teilen sich mehrere Arten eine Auswahl.
    public var familie: String?
    public var extras: [String: String] = [:]
    /// Steht im leeren Feld „Titel“; ohne Angabe „ohne“.
    public var titelHinweis: String?

    public init(typ: String, name: String, symbol: String, familie: String? = nil) {
        (self.typ, self.name, self.symbol, self.familie) = (typ, name, symbol, familie)
    }
}

/// Die Belegung einer Taste, soweit ein Plugin sie lesen und ändern darf.
public struct TasteDaten: Sendable, Equatable {
    /// Art der Taste; ein Plugin darf sie auf eine andere seiner Arten ändern.
    public var typ: String?
    public var titel: String?
    /// Wofür die Taste steht: eine Aktion, ein Gerät, eine Adresse.
    public var ziel: String?
    public var werte: [String: String]

    public init(typ: String? = nil, titel: String? = nil, ziel: String? = nil, werte: [String: String] = [:]) {
        (self.typ, self.titel, self.ziel, self.werte) = (typ, titel, ziel, werte)
    }
}

/// Wie eine Taste aussieht: Zeichen, Farbe und Beschriftung.
public struct TasteBild {
    public var symbol: String
    public var farbe: Color
    public var titel: String?
    /// Stand unter dem Zeichen, etwa „40 %“.
    public var wert: String?
    /// Füllt die ganze Taste, mit zwei Zeilen darunter (Cover mit Titel und Interpret).
    public var bild: NSImage?
    public var zeilen: [String]
    /// Kleine Zeile unter dem Wert.
    public var unterzeile: String?
    /// Die Taste leuchtet in der Farbe, etwa weil das Licht an ist.
    public var hervorgehoben: Bool
    /// Eigene Zeichnung statt Zeichen und Wert; die App setzt nur den Titel darunter.
    public var ansicht: AnyView?
    public var extras: [String: String] = [:]
    /// Farbe der Taste selbst; ohne Angabe die übliche.
    public var grundfarbe: Color?

    public init(symbol: String, farbe: Color, titel: String? = nil, wert: String? = nil, bild: NSImage? = nil, zeilen: [String] = [],
                unterzeile: String? = nil, hervorgehoben: Bool = false) {
        (self.unterzeile, self.hervorgehoben) = (unterzeile, hervorgehoben)
        (self.symbol, self.farbe, self.titel) = (symbol, farbe, titel)
        (self.wert, self.bild, self.zeilen) = (wert, bild, zeilen)
    }
}

/// Ein Regler, der sich beim Halten öffnet; Ziehen stellt ihn.
public struct TastenRegler {
    public var name: String
    /// 0…1; ohne bekannten Stand öffnet sich nichts, sonst würde blind geschrieben.
    public var wert: Double?
    public var farbe: Color
    public var setzen: @MainActor (Double) -> Void

    public init(name: String, wert: Double?, farbe: Color, setzen: @escaping @MainActor (Double) -> Void) {
        (self.name, self.wert, self.farbe, self.setzen) = (name, wert, farbe, setzen)
    }
}

@frozen public enum FreigabeStand: Equatable, Sendable {
    case erteilt, fehlt, offen, unbekannt
}

/// Eine Erlaubnis von macOS, die nur dieses Plugin braucht.
public struct PluginFreigabe {
    public var kennung: String
    public var name: String
    public var wozu: String
    /// Liste in den Systemeinstellungen, z. B. „Privacy_Automation“.
    public var liste: String
    /// Statt „Erlauben“ steht „Prüfen“ auf dem Knopf.
    public var pruefen: Bool
    public var gebraucht: @MainActor () -> Bool
    public var stand: @MainActor () -> (FreigabeStand, String)
    /// `false`: Die Liste in den Systemeinstellungen öffnen.
    public var erlauben: @MainActor () async -> Bool

    public init(kennung: String, name: String, wozu: String, liste: String, pruefen: Bool = false,
                gebraucht: @escaping @MainActor () -> Bool = { true }, stand: @escaping @MainActor () -> (FreigabeStand, String),
                erlauben: @escaping @MainActor () async -> Bool) {
        (self.kennung, self.name, self.wozu, self.liste, self.pruefen) = (kennung, name, wozu, liste, pruefen)
        (self.gebraucht, self.stand, self.erlauben) = (gebraucht, stand, erlauben)
    }
}

/// Die Einstellungen einer Kachel im Layout, soweit ein Plugin sie lesen und ändern darf.
public struct KachelDaten: Sendable, Equatable {
    /// Alarm, wenn die letzte Sicherung so viele Tage alt ist.
    public static let warnTageVorgabe = 14

    public var titel: String?
    /// Ohne Angabe die Vorgabe, 0 nie.
    public var warnTage: Int?
    public var datei: String?
    public var darstellung: String?
    public var farbe: String?
    /// Eigene Einstellungen eines Plugins.
    public var werte: [String: String]

    public var warnTageWirksam: Int { warnTage ?? Self.warnTageVorgabe }

    public init(titel: String? = nil, warnTage: Int? = nil, datei: String? = nil, darstellung: String? = nil,
                farbe: String? = nil, werte: [String: String] = [:]) {
        (self.titel, self.warnTage, self.datei, self.darstellung, self.werte) = (titel, warnTage, datei, darstellung, werte)
        self.farbe = farbe
    }
}

/// Banner „nicht verbunden“ am oberen Rand.
public struct VerbindungsHinweis {
    public var titel: String
    public var grund: String
    public var neu: @MainActor () -> Void

    public init(titel: String, grund: String, neu: @escaping @MainActor () -> Void) {
        (self.titel, self.grund, self.neu) = (titel, grund, neu)
    }
}

/// Ein Modul als Plugin. Die Bibliothek `libXyPlugin.dylib` exportiert dazu `touchDeckSchnittstelle_XyPlugin`
/// und `touchDeck_XyPlugin`.
@MainActor open class TouchDeckPlugin: NSObject {
    /// Bei jeder Ergänzung erhöhen. Ältere Plugins bis hinab zu `mindestens` laufen weiter.
    public static var schnittstelle: Int32 { 9 }
    /// Erst nach einer unverträglichen Änderung anheben; dann müssen alle Plugins neu gebaut werden.
    public static var mindestens: Int32 { 6 }

    public override init() { super.init() }

    /// Kennung des Moduls; daran hängt auch sein Schalter.
    open var kennung: String { "" }
    open var name: String { kennung }
    open var kacheln: [KachelArt] { [] }
    /// Gehört zur Grundausstattung und ist auch bei einer neuen Installation eingeschaltet.
    open var grundstock: Bool { false }
    /// Alle zwei Sekunden, mit den Kachelarten aller Layouts: für Daten, die auch unsichtbar gesammelt werden.
    open func takt(_ typen: Set<String>) {}

    /// Beim Start und bei jedem Ein- und Ausschalten.
    open func eingeschaltet(_ an: Bool) {}
    /// Einmal beim Start der App, wenn eingeschaltet.
    open func appStart() {}
    open var eigeneFreigaben: [PluginFreigabe] { [] }

    open var tasten: [TastenArt] { [] }
    /// Belegung einer frisch angelegten Taste.
    open func tasteNeu(_ typ: String) -> TasteDaten { TasteDaten() }
    open func tasteBild(_ typ: String, _ daten: TasteDaten) -> TasteBild { TasteBild(symbol: "questionmark", farbe: Theme.text, titel: daten.titel) }
    /// `false`, wenn es nicht ging und eine Sequenz abbrechen soll.
    open func tasteAusfuehren(_ typ: String, _ daten: TasteDaten) async -> Bool { false }
    /// Regler für eine gehaltene Taste; `nil`: keiner.
    open func tasteRegler(_ typ: String, _ daten: TasteDaten) -> TastenRegler? { nil }
    open func tasteEinstellungen(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView { AnyView(EmptyView()) }
    /// Beschreibung in der Liste einer Sequenz.
    open func tasteKurz(_ typ: String, _ daten: TasteDaten) -> String { tasteBild(typ, daten).titel ?? name }
    /// Neue Belegung, auch mit Auswahlfenster; `nil`: abgebrochen. `alt`: was bisher auf der Taste lag.
    open func tasteFragen(_ typ: String, alt: TasteDaten?, schritt: Bool) -> TasteDaten? {
        var daten = tasteNeu(typ)
        daten.typ = typ
        return daten
    }
    /// Abschnitt „Verhalten“ in den Tasteneinstellungen; `nil`: keiner.
    open func tasteVerhalten(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView? { nil }
    /// Vorschlag für die Symbolwahl („mdi:…“).
    open func tasteZeichen(_ typ: String, _ daten: TasteDaten) -> String? { nil }
    /// Eigenes Antippen, etwa mit Doppeltipp; `false`: die App führt die Taste aus.
    open func tasteDruecken(_ typ: String, _ daten: TasteDaten) -> Bool { false }
    /// Was beim Halten geschieht; `nil`: nichts.
    open func tasteHalten(_ typ: String, _ daten: TasteDaten) -> (@MainActor () -> Void)? { nil }
    /// Der Schritt beim Rückwärtslaufen einer Sequenz; `nil`: entfällt.
    open func tasteRueckwaerts(_ typ: String, _ daten: TasteDaten) -> TasteDaten? { nil }
    /// Pause zwischen zwei Schritten dieses Plugins, in Sekunden.
    open var tasteAbstand: Double { 0 }
    /// Nach einer Sequenz nachsehen, ob alles geschaltet hat; `nil`: nichts zu prüfen.
    open func sequenzPruefung(_ schritte: [(typ: String, daten: TasteDaten)]) -> (@MainActor () async -> Bool)? { nil }
    /// Nach Ruhezustand oder Netzwechsel.
    open func neuVerbinden() {}
    /// Banner, solange etwas Eingerichtetes nicht verbunden ist.
    open var hinweis: VerbindungsHinweis? { nil }
    /// Freigaben, die schon das eingeschaltete Plugin braucht, auch ohne Kachel.
    open var dauerFreigaben: Set<String> { [] }
    open var netzVerbunden: Bool { false }
    /// Vor dem Beenden der App.
    open func appEnde() {}
    /// Offener Weg für alles, wofür es noch keinen eigenen Einstieg gibt; `nil`: kennt das Plugin nicht.
    open func nachricht(_ name: String, _ werte: [String: String]) -> [String: String]? { nil }
    /// Gebrauchte Freigaben, solange eine seiner Kacheln im Layout ist: „netz“, „vollzugriff“, „kontakte“.
    open var freigaben: Set<String> { [] }

    open func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(EmptyView()) }
    /// Abschnitte im Bearbeiten-Feld einer Kachel; den Titel ergänzt die App.
    open func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView { AnyView(EmptyView()) }
    /// Was sich beim Antippen der Kachel öffnet, wenn nichts anderes eingestellt ist.
    open func ziel(_ typ: String) -> String? { nil }

    /// Symbol und Abschnitte einer eigenen Unterseite in den Einstellungen; ohne Symbol gibt es keine.
    open var einstellungenSymbol: String? { nil }
    open func einstellungen() -> AnyView { AnyView(EmptyView()) }
    /// Kurzer Stand für die Übersicht der Einstellungen.
    open var status: String { "" }
    /// Holt den Stand einmal sofort, für Standbild und Messausgabe.
    open func einmalLaden() async {}

    // Ab Schnittstelle 7.

    /// Das Gerät des Plugins ist gerade nicht da (siehe `KachelArt.brauchtGeraet`).
    open var geraetFehlt: Bool { false }
    open var geraetName: String { "Gerät" }
    /// Eigene Gesten einer Taste (Tippen, Halten, Ziehen); `nil`: die App übernimmt.
    open func tasteBedienung(_ typ: String, _ daten: TasteDaten, ausfuehren: @escaping @MainActor () -> Void) -> TastenBedienung? { nil }
    /// `false`: Die Taste zeigt kein wählbares Zeichen.
    open func tasteHatZeichen(_ typ: String, _ daten: TasteDaten) -> Bool { true }
    /// Liegt über dem Deck: große Fenster, aufgeklappte Regler, Felder zum Bearbeiten.
    open func deckUeberlagerung(_ lage: DeckLage) -> AnyView? { nil }
    /// Fertige Seiten und Layouts des Plugins.
    open func vorlagen(hochkant: Bool) -> [PluginVorlage] { [] }
    /// Einträge im Menü „+ Neu“, die die Seite aufbauen.
    open var befehle: [PluginBefehl] { [] }
    /// Eine Kachel wird neu eingefügt; `vorhandene` sind die des Layouts.
    open func kachelNeu(_ typ: String, _ daten: KachelDaten, vorhandene: [(typ: String, daten: KachelDaten)]) -> KachelDaten { daten }
    /// Eine Kachel wird verdoppelt.
    open func kachelKopie(_ typ: String, _ daten: KachelDaten) -> KachelDaten { daten }
    /// Verhalten und Aussehen einer Vorlage aus der Bibliothek übernehmen; Ziel und Titel bleiben.
    open func kachelUebernehmen(_ typ: String, _ daten: KachelDaten, von vorlage: KachelDaten) -> KachelDaten { daten }
    open func tasteUebernehmen(_ typ: String, _ daten: TasteDaten, von vorlage: TasteDaten) -> TasteDaten { daten }

    // Ab Schnittstelle 8.

    /// Ein Sammel-Plugin bringt mehrere Teile mit. Die App behandelt jeden wie ein eigenes Plugin
    /// (Schalter, Einstellungen, Kacheln); vom Sammel-Plugin selbst nutzt sie dann nur den Namen.
    open var teile: [TouchDeckPlugin] { [] }

    // Ab Schnittstelle 9.

    /// Kann diese Kachelart gerade nichts tun? Gefragt wird alle zwei Sekunden und nur für Arten mit
    /// `Ersatzregel.beiAusfall`, für die im Layout ein Ersatz gewählt ist, auch während die Kachel ersetzt ist.
    /// Die Antwort darf deshalb nicht davon abhängen, dass die Kachel zu sehen ist, und muss sofort kommen
    /// (siehe `Erreichbarkeit`). Nicht eingerichtet ist kein Ausfall.
    open func ausgefallen(_ typ: String) -> Bool { geraetFehlt }
}
