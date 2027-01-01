import Foundation
import Testing
@testable import TouchDeck
@testable import HomeAssistantPlugin
import TouchDeckKit

private func verzeichnis() -> HAVerzeichnis {
    var v = HAVerzeichnis()
    v.lesen(HAVerzeichnis.befehle[0], [["area_id": "kueche", "name": "Küche", "floor_id": "eg"], ["area_id": "buero", "name": "Büro"]])
    v.lesen(HAVerzeichnis.befehle[1], [["floor_id": "eg", "name": "Erdgeschoss", "level": 0]])
    v.lesen(HAVerzeichnis.befehle[2], [["id": "g1", "name": "Hue", "area_id": "kueche"]])
    v.lesen(HAVerzeichnis.befehle[3], ["entities": [["ei": "light.decke", "di": "g1"], ["ei": "switch.radio", "di": "g1", "ai": "buero"],
                                                    ["ei": "sensor.signal", "di": "g1", "ec": 1], ["ei": "light.alt", "hb": true]]])
    return v
}

/// Raum vom Eintrag, sonst vom Gerät; Diagnose und Verstecktes zunächst ausgeblendet.
@Test func haAuswahlOrdnetNachRaum() {
    let zustaende = Dictionary(uniqueKeysWithValues: ["light.decke", "switch.radio", "sensor.signal", "light.alt", "lock.tuer"].map {
        ($0, HAZustand(wert: "off", name: $0 == "light.decke" ? "Küche Decke" : $0))
    })
    let l = HAZiele.ha(zustaende: zustaende, verzeichnis: verzeichnis(), verwendung: .taste, titel: "", imLayout: [])
    func ziel(_ id: String) -> Ziel? { l.ziele.first { $0.id == id } }
    #expect(ziel("light.decke")?.unter == "Küche" && ziel("switch.radio")?.unter == "Büro" && ziel("lock.tuer")?.ort == "ohne")
    #expect(ziel("sensor.signal")?.verborgen == true && ziel("light.alt")?.verborgen == true)
    #expect(l.orte.map(\.id) == ["kueche", "buero", "ohne"])
    // Wörter in beliebiger Reihenfolge, auch Raum und Etage zählen.
    let treffer = l.gefiltert("decke erdgeschoss", ort: Zielliste.alle, favoriten: [], zuletzt: [], verborgene: false)
    #expect(treffer.ziele.map(\.id) == ["light.decke"])
    let alle = l.gefiltert("", ort: Zielliste.alle, favoriten: [], zuletzt: [], verborgene: false)
    #expect(alle.fehlen == 2 && alle.ziele.count == 3)
    let gruppe = HAZiele.ha(zustaende: zustaende, verzeichnis: verzeichnis(), verwendung: .gruppe, titel: "", imLayout: [])
    #expect(Set(gruppe.ziele.map(\.id)) == ["light.decke", "switch.radio", "light.alt"])
    #expect(HAZiele.kurzName("Küche Decke", raum: "Küche") == "Decke" && HAZiele.kurzName("Küche", raum: "Küche") == "Küche")
}

/// Eine Datei im alten Aufbau lädt unverändert und bleibt als Kopie erhalten.
@MainActor @Test func alterAufbauBleibtAlsKopie() throws {
    let ordner = FileManager.default.temporaryDirectory.appending(path: "touchdeck-\(UUID())")
    defer { try? FileManager.default.removeItem(at: ordner) }
    let datei = ordner.appending(path: "config.json")
    var alt = Config.standard
    alt.version = 2
    try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    try JSONEncoder().encode(alt).write(to: datei)
    let store = ConfigStore(datei: datei)
    #expect(store.fehler == nil && store.config.version == Config.aktuelleVersion && store.config.layouts == alt.layouts)
    #expect(FileManager.default.fileExists(atPath: ordner.appending(path: "config-v2.json").path))
}
