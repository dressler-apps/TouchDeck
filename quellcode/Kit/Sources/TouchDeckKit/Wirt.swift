import Foundation

/// Solange bearbeitet wird, verlässt kein Steuerbefehl das Programm.
/// Jede Funktion, die ein Gerät oder ein anderes Programm verstellt, fragt hier nach.
@MainActor
public enum Sperre {
    public static var aktiv = false
}

/// Was die App einem Plugin anbietet.
@MainActor
public enum Wirt {
    /// Globale Einstellungen eines Plugins. Sie liegen in der Konfiguration, wandern also mit der Sicherung.
    /// In einer Ansicht gelesen, zeichnet sie sich bei Änderungen neu.
    public static var werte: (_ kennung: String) -> [String: String] = { _ in [:] }
    public static var werteSetzen: (_ kennung: String, _ werte: [String: String]) -> Void = { _, _ in }
    /// Favoriten und zuletzt Benutztes der Zielauswahl.
    public static var favoriten: () -> [Zielverweis] = { [] }
    public static var favoritWechseln: (_ verweis: Zielverweis) -> Void = { _ in }
    public static var zuletzt: () -> [Zielverweis] = { [] }
    public static var zuletztMerken: (_ verweise: [Zielverweis]) -> Void = { _ in }
    /// Alle Kacheln aller Layouts mit ihren Einstellungen; so weiß ein Plugin, was es sammeln muss.
    public static var kacheln: () -> [(typ: String, daten: KachelDaten)] = { [] }
    /// Was das gezeigte Layout enthält, für „Im Layout“ in der Auswahl.
    public static var imLayout: () -> (kacheln: [KachelDaten], tasten: [TasteDaten]) = { ([], []) }
    /// Offener Weg zur App für alles, wofür es noch keine eigene Funktion gibt; `nil`: kennt diese Version nicht.
    /// Bekannt: „version“ → ["version"], „oeffnen“ mit ["ziel"] (Webadresse, „app:<Kennung>“ oder Pfad).
    public static var frage: (_ name: String, _ werte: [String: String]) -> [String: String]? = { _, _ in nil }
    /// Tastenkürzel an das vordere Programm; `false`, wenn die Freigabe fehlt oder gesperrt ist.
    public static var kuerzelSenden: (_ code: UInt16, _ flags: UInt) -> Bool = { _, _ in false }
    public static var melden: (_ text: String) -> Void = { _ in }
    public static var reglerOeffnen: (_ regler: TastenRegler) -> Void = { _ in }
    /// Zugweg seit dem Öffnen, `strecke` für den ganzen Regler.
    public static var reglerZiehen: (_ hoehe: CGFloat, _ strecke: CGFloat) -> Void = { _, _ in }
    public static var reglerSchliessen: () -> Void = {}
    public static var reglerOffen: () -> Bool = { false }
    public static var freigabenZeigen: () -> Void = {}
    /// Dateiauswahl über dem Deck; `fertig` kommt nur, wenn etwas gewählt wurde.
    public static var dateiWaehlen: (_ hinweis: String, _ endung: String, _ fertig: @escaping (URL) -> Void) -> Void = { _, _, _ in }
}
