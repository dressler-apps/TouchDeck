import os

/// Was die geladenen Plugins anbieten, von überall lesbar (auch beim Rechnen mit der Konfiguration).
enum Verzeichnis {
    private struct Inhalt: Sendable {
        var module: [String: String] = [:]
        var grundstock: Set<String> = []
        var tasten: [String: (modul: String, art: TastenArt)] = [:]
        var kacheln: [String: (modul: String, art: KachelArt)] = [:]
        /// Arten in der Reihenfolge ihrer Anmeldung, nach Modulkennung sortiert.
        var arten: [(modul: String, art: KachelArt)] {
            kacheln.values.sorted { ($0.modul, $0.art.typ) < ($1.modul, $1.art.typ) }
        }
    }

    private static let inhalt = OSAllocatedUnfairLock(initialState: Inhalt())

    static func anmelden(_ modul: String, name: String, kacheln: [KachelArt], grundstock: Bool = false, tasten: [TastenArt] = []) {
        inhalt.withLock { i in
            i.module[modul] = name
            if grundstock { i.grundstock.insert(modul) }
            for art in kacheln { i.kacheln[art.typ] = (modul, art) }
            for art in tasten { i.tasten[art.typ] = (modul, art) }
        }
    }

    static var tasten: [TastenArt] { inhalt.withLock { $0.tasten.values.map(\.art).sorted { $0.typ < $1.typ } } }
    static func taste(_ typ: String) -> (modul: String, art: TastenArt)? { inhalt.withLock { $0.tasten[typ] } }
    static var grundstock: Set<String> { inhalt.withLock { $0.grundstock } }
    static var module: [String: String] { inhalt.withLock { $0.module } }
    static var arten: [KachelArt] { inhalt.withLock { $0.arten.map(\.art) } }
    static func kachel(_ typ: Kachel.Typ) -> KachelArt? { inhalt.withLock { $0.kacheln[typ.rawValue]?.art } }
    static func modul(_ typ: Kachel.Typ) -> String? { inhalt.withLock { $0.kacheln[typ.rawValue]?.modul } }
}
