import Foundation
import TouchDeckKit

/// Räume, Etagen und Geräte aus Home Assistant; nur zum Ordnen der Auswahl.
struct HAVerzeichnis: Equatable, Sendable {
    struct Raum: Equatable, Sendable { var name: String; var etage: String? }
    struct Etage: Equatable, Sendable { var name: String; var stufe: Int }
    struct Geraet: Equatable, Sendable { var name: String?; var raum: String? }
    struct Eintrag: Equatable, Sendable {
        var raum: String?
        var geraet: String?
        var versteckt = false
        /// Diagnose oder Konfiguration, etwa Signalstärke.
        var nebensache = false
    }

    var raeume: [String: Raum] = [:]
    var etagen: [String: Etage] = [:]
    var geraete: [String: Geraet] = [:]
    var eintraege: [String: Eintrag] = [:]

    /// Die vier Listenbefehle.
    static let befehle = ["config/area_registry/list", "config/floor_registry/list",
                          "config/device_registry/list", "config/entity_registry/list_for_display"]

    mutating func lesen(_ befehl: String, _ ergebnis: Any?) {
        let liste = ergebnis as? [[String: Any]] ?? []
        switch befehl {
        case Self.befehle[0]:
            raeume = Dictionary(liste.compactMap { o in
                (o["area_id"] as? String).map { ($0, Raum(name: o["name"] as? String ?? $0, etage: o["floor_id"] as? String)) }
            }, uniquingKeysWith: { a, _ in a })
        case Self.befehle[1]:
            etagen = Dictionary(liste.compactMap { o in
                (o["floor_id"] as? String).map { ($0, Etage(name: o["name"] as? String ?? $0, stufe: o["level"] as? Int ?? 0)) }
            }, uniquingKeysWith: { a, _ in a })
        case Self.befehle[2]:
            geraete = Dictionary(liste.compactMap { o in
                (o["id"] as? String).map { ($0, Geraet(name: o["name_by_user"] as? String ?? o["name"] as? String, raum: o["area_id"] as? String)) }
            }, uniquingKeysWith: { a, _ in a })
        default:
            let o = ergebnis as? [String: Any]
            eintraege = Dictionary((o?["entities"] as? [[String: Any]] ?? []).compactMap { e in
                (e["ei"] as? String).map { ($0, Eintrag(raum: e["ai"] as? String, geraet: e["di"] as? String,
                                                        versteckt: e["hb"] as? Bool ?? false, nebensache: e["ec"] != nil)) }
            }, uniquingKeysWith: { a, _ in a })
        }
    }

    /// Kennung des Raums: zuerst der des Eintrags, sonst der seines Geräts.
    func raum(_ id: String) -> String? {
        guard let e = eintraege[id] else { return nil }
        let r = e.raum ?? e.geraet.flatMap { geraete[$0]?.raum }
        return r.flatMap { raeume[$0] == nil ? nil : $0 }
    }
}
