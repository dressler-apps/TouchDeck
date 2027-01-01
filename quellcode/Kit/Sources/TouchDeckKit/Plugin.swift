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
