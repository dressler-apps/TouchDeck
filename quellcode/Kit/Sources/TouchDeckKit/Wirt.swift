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
