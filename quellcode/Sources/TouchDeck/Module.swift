import Foundation

/// Besondere Funktionen, die sich ein- und ausschalten lassen. Ausgeschaltet tauchen sie in keiner Auswahl auf,
/// bauen keine Verbindung auf und fragen keine Freigaben ab; vorhandene Kacheln und Tasten bleiben erhalten.
struct Modul: RawRepresentable, Hashable, Identifiable, Sendable {
    let rawValue: String
    var id: String { rawValue }

    /// Alle Funktionen, in Einstellungen und Menü „+ Neu“ alphabetisch nach ihrem Namen.
    static var allCases: [Modul] {
        sortiert(Verzeichnis.module)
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

    var name: String { Verzeichnis.module[rawValue] ?? rawValue }

    init(rawValue: String) { self.rawValue = rawValue }

    init?(_ kachel: Kachel.Typ) {
        if let kennung = Verzeichnis.modul(kachel) { self.init(rawValue: kennung) }
        else { return nil }
    }

    init?(_ art: Tastenart) {
        guard let kennung = Verzeichnis.taste(art.rawValue)?.modul else { return nil }
        self.init(rawValue: kennung)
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

    /// Ein Sammel-Plugin hat nur einen Schalter: Ist nur ein Teil aus, ist wieder alles an.
    mutating func sammlungenAngleichen(_ sammlung: [String: String]) {
        for teile in Dictionary(grouping: sammlung.keys, by: { sammlung[$0]! }).values
        where teile.contains(where: { !ohneModule.contains($0) }) {
            ohneModule.removeAll { teile.contains($0) }
        }
    }

    var moduleAus: Set<Modul> { Set(Modul.allCases.filter { !aktiv($0) }) }

    func angebot(_ kachel: Kachel.Typ) -> Bool { Modul(kachel).map(aktiv) ?? true }

    /// Arten für eine Taste bzw. für einen Schritt einer Sequenz, ohne ausgeschaltete Module.
    func tastenarten(schritt: Bool) -> [Tastenart] {
        Tastenart.angebot(schritt: schritt).filter { Modul($0).map(aktiv) ?? true }
    }
}
