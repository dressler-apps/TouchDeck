import AppKit

/// Tippen in einer Kachel: Solange sie sucht, nimmt das Deck auch die echte Tastatur an, ohne die App zu aktivieren.
@MainActor
public enum Tippen {
    /// Bekommt jeden Anschlag, solange es gesetzt ist.
    public static private(set) var empfaenger: ((NSEvent) -> Void)?
    /// Vom Fenster gesetzt: Eingaben annehmen bzw. die Tastatur zurückgeben.
    public static var fenster: (Bool) -> Void = { _ in }

    public static func beginnen(_ e: @escaping (NSEvent) -> Void) {
        empfaenger = e
        fenster(true)
    }

    public static func beenden() {
        guard empfaenger != nil else { return }
        empfaenger = nil
        fenster(false)
    }
}
