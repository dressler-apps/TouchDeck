import Foundation

/// Besondere Funktionen, die sich ein- und ausschalten lassen. Ausgeschaltet tauchen sie in keiner Auswahl auf,
/// bauen keine Verbindung auf und fragen keine Freigaben ab; vorhandene Kacheln und Tasten bleiben erhalten.
struct Modul: RawRepresentable, Hashable, Identifiable, Sendable {
    let rawValue: String
    var id: String { rawValue }

    static let homeAssistant = Modul(rawValue: "homeAssistant"), sq = Modul(rawValue: "sq")
    static let spotify = Modul(rawValue: "spotify"), teams = Modul(rawValue: "teams")

    private static let eingebaut: [Modul: String] = [
        .homeAssistant: "Home Assistant", .sq: "Mischpult Allen & Heath SQ", .spotify: "Spotify",
        .teams: "Microsoft Teams",
    ]

    /// Alle Funktionen, in Einstellungen und Menü „+ Neu“ alphabetisch nach ihrem Namen.
    static var allCases: [Modul] {
        let feste = Dictionary(uniqueKeysWithValues: eingebaut.map { ($0.key.rawValue, $0.value) })
        return sortiert(Verzeichnis.module.merging(feste) { _, fest in fest })
    }

    /// Sortiert Kennungen nach den zugehörigen Namen, wie im Finder: Groß- und Kleinschreibung zählt nicht,
    /// Umlaute stehen bei ihrem Grundbuchstaben. Bei gleichem Namen entscheidet die Kennung.
    static func sortiert(_ namen: [String: String]) -> [Modul] {
        namen.sorted { a, b in
            let vergleich = a.value.localizedStandardCompare(b.value)
            return vergleich == .orderedSame ? a.key < b.key : vergleich == .orderedAscending
        }
        .map { Modul(rawValue: $0.key) }
    }

    var name: String { Self.eingebaut[self] ?? Verzeichnis.module[rawValue] ?? rawValue }

    init(rawValue: String) { self.rawValue = rawValue }

    init?(_ kachel: Kachel.Typ) {
        switch kachel {
        case .haWert: self = .homeAssistant
        case .spotify: self = .spotify
        default:
            if kachel.brauchtPult { self = .sq }
            else if let kennung = Verzeichnis.modul(kachel) { self.init(rawValue: kennung) }
            else { return nil }
        }
    }

    init?(_ art: Tastenart) {
        switch art {
        case .ha: self = .homeAssistant
        case .sq: self = .sq
        case .spotify: self = .spotify
        case .teams: self = .teams
        default: return nil
        }
    }
}

extension Config {
    func aktiv(_ modul: Modul) -> Bool {
        !ohneModule.contains(modul.rawValue)
    }

    mutating func schalten(_ modul: Modul, _ an: Bool) {
        if an { ohneModule.removeAll { $0 == modul.rawValue } }
        else if aktiv(modul) { ohneModule.append(modul.rawValue) }
    }

    var moduleAus: Set<Modul> { Set(Modul.allCases.filter { !aktiv($0) }) }

    func angebot(_ kachel: Kachel.Typ) -> Bool { Modul(kachel).map(aktiv) ?? true }

    /// Arten für eine Taste bzw. für einen Schritt einer Sequenz, ohne ausgeschaltete Module.
    func tastenarten(schritt: Bool) -> [Tastenart] {
        Tastenart.angebot(schritt: schritt).filter { Modul($0).map(aktiv) ?? true }
    }
}
