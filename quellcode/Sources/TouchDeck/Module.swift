/// Besondere Funktionen, die sich ein- und ausschalten lassen. Ausgeschaltet tauchen sie in keiner Auswahl auf,
/// bauen keine Verbindung auf und fragen keine Freigaben ab; vorhandene Kacheln und Tasten bleiben erhalten.
struct Modul: RawRepresentable, Hashable, Identifiable, Sendable {
    let rawValue: String
    var id: String { rawValue }

    static let homeAssistant = Modul(rawValue: "homeAssistant"), sq = Modul(rawValue: "sq")
    static let spotify = Modul(rawValue: "spotify"), teams = Modul(rawValue: "teams"), drohne = Modul(rawValue: "drohne")

    private static let eingebaut: [Modul: String] = [
        .homeAssistant: "Home Assistant", .sq: "Mischpult Allen & Heath SQ", .spotify: "Spotify",
        .teams: "Microsoft Teams", .drohne: "Drohnenwetter (Flugampel)",
    ]
    /// Gewohnte Reihenfolge in Einstellungen und Menü; unbekannte Plugins folgen danach.
    private static let reihenfolge = ["homeAssistant", "sq", "claude", "spotify", "teams", "drohne", "devonthink", "synology", "nachrichten", "timer", "kalender", "abfahrten",
                                      "zwischenablage", "programme", "downloads", "timemachine", "akku", "ton"]

    static var allCases: [Modul] {
        let da = Set(eingebaut.keys.map(\.rawValue)).union(Verzeichnis.module.keys)
        return (reihenfolge.filter(da.contains) + da.subtracting(reihenfolge).sorted()).map(Modul.init(rawValue:))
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
        modul == .drohne ? drohnenwetter : !ohneModule.contains(modul.rawValue)
    }

    mutating func schalten(_ modul: Modul, _ an: Bool) {
        if modul == .drohne { drohnenwetter = an }
        else if an { ohneModule.removeAll { $0 == modul.rawValue } }
        else if aktiv(modul) { ohneModule.append(modul.rawValue) }
    }

    var moduleAus: Set<Modul> { Set(Modul.allCases.filter { !aktiv($0) }) }

    func angebot(_ kachel: Kachel.Typ) -> Bool { Modul(kachel).map(aktiv) ?? true }

    /// Arten für eine Taste bzw. für einen Schritt einer Sequenz, ohne ausgeschaltete Module.
    func tastenarten(schritt: Bool) -> [Tastenart] {
        Tastenart.angebot(schritt: schritt).filter { Modul($0).map(aktiv) ?? true }
    }
}
