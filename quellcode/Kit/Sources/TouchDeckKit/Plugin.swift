import AppKit
import SwiftUI

/// Abschnitt im Menü „+ Neu“ für allgemeine Kacheln; ohne Angabe steht die Art beim Plugin selbst.
public enum KachelGruppe: String, Sendable {
    case alltag, mac, draussen
}

extension EnvironmentValues {
    /// Kennung des Bausteins, in dem eine Kachel steckt; bleibt über Seitenwechsel gleich.
    @Entry public var bausteinID = ""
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
    public var gruppe: KachelGruppe?
    /// Vorgabefarbe, wenn beim Bearbeiten eine Farbe wählbar sein soll.
    public var farbe: String?

    public init(typ: String, name: String, breite: Int, hoehe: Int, titel: String? = nil, wischbar: Bool = true, gewicht: Double = 1,
                gruppe: KachelGruppe? = nil, farbe: String? = nil) {
        (self.typ, self.name, self.breite, self.hoehe) = (typ, name, breite, hoehe)
        (self.titel, self.wischbar, self.gewicht) = (titel, wischbar, gewicht)
        (self.gruppe, self.farbe) = (gruppe, farbe)
    }
}

/// Eine Tastenart, die ein Plugin anbietet; auch als Schritt einer Sequenz.
public struct TastenArt: Sendable {
    /// Steht so im Layout.
    public var typ: String
    /// Name im Menü der Tastenarten.
    public var name: String
    public var symbol: String

    public init(typ: String, name: String, symbol: String) {
        (self.typ, self.name, self.symbol) = (typ, name, symbol)
    }
}

/// Die Belegung einer Taste, soweit ein Plugin sie lesen und ändern darf.
public struct TasteDaten: Sendable, Equatable {
    public var titel: String?
    /// Wofür die Taste steht: eine Aktion, ein Gerät, eine Adresse.
    public var ziel: String?
    public var werte: [String: String]

    public init(titel: String? = nil, ziel: String? = nil, werte: [String: String] = [:]) {
        (self.titel, self.ziel, self.werte) = (titel, ziel, werte)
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

    public init(symbol: String, farbe: Color, titel: String? = nil, wert: String? = nil, bild: NSImage? = nil, zeilen: [String] = []) {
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

public enum FreigabeStand: Equatable, Sendable {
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

/// Ein Modul als Plugin. Die Bibliothek `libXyPlugin.dylib` exportiert dazu `touchDeckSchnittstelle_XyPlugin`
/// und `touchDeck_XyPlugin`.
@MainActor open class TouchDeckPlugin: NSObject {
    /// Erhöhen, sobald sich etwas Öffentliches in TouchDeckKit unverträglich ändert.
    public static let schnittstelle: Int32 = 3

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
}
