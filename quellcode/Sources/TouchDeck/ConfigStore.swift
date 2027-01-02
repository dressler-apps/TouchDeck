import Foundation
import Observation

/// Lädt config.json, legt sie beim ersten Start an und lädt sie bei Änderungen neu.
/// Eine fehlerhafte Datei wird nie überschrieben: die letzte gültige Konfiguration bleibt aktiv.
@MainActor @Observable
final class ConfigStore {
    private(set) var config = Config.standard
    private(set) var fehler: String?
    /// Das Mischpult fehlt schon eine Weile.
    var pultFehlt = false
    /// Kachelarten, die schon eine Weile nichts tun können.
    private(set) var ausgefallen: Set<Kachel.Typ> = []
    @ObservationIgnored private var ausfallSeit: [Kachel.Typ: Date] = [:]
    /// Erst nach einer Weile umbauen, damit bei kurzen Aussetzern nichts springt; zurück geht es sofort.
    func ausfaellePruefen(jetzt: Date = Date(), _ faellt: (Kachel.Typ) -> Bool) {
        let fehlt = config.artenMitErsatz.filter(faellt)
        ausfallSeit = Dictionary(uniqueKeysWithValues: fehlt.map { ($0, ausfallSeit[$0] ?? jetzt) })
        let neu = Set(ausfallSeit.filter { jetzt.timeIntervalSince($0.value) >= 10 }.keys)
        if neu != ausgefallen { ausgefallen = neu }
    }
    /// Beim Bearbeiten ist immer das Original zu sehen.
    var bearbeitet = false

    /// Was gerade zu sehen ist; die gespeicherten Layouts bleiben unverändert.
    var gezeigt: Layout {
        bearbeitet ? config.layout : config.angezeigt(pultFehlt: pultFehlt, ausgefallen: ausgefallen)
    }
    var gezeigteTasten: [Tastenfeld] { gezeigt.tasten ?? config.seiten }

    let datei: URL
    /// Es gab noch keine Konfiguration: dann öffnet sich die Einrichtung.
    @ObservationIgnored private(set) var ersterStart = false
    @ObservationIgnored private var letzterInhalt: Data?
    @ObservationIgnored private var timer: Timer?
    /// Meldet jede Änderung aus der App (vorher, nachher), für Rückgängig.
    @ObservationIgnored var protokoll: (Config, Config) -> Void = { _, _ in }
    /// Die Datei wurde von außen geändert.
    @ObservationIgnored var vonAussen: () -> Void = {}

    static var standardDatei: URL {
        URL.applicationSupportDirectory.appending(path: "TouchDeck/config.json")
    }

    init(datei: URL = ConfigStore.standardDatei) {
        self.datei = datei
        if !FileManager.default.fileExists(atPath: datei.path) {
            ersterStart = true
            speichern(.erststart)
        }
        laden()
    }

    /// Prüft sekündlich den Inhalt. Robuster als ein Dateiwächter, weil Editoren die Datei oft ersetzen.
    func ueberwachen() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.laden() }
        }
        timer?.tolerance = 0.5
    }

    func laden() {
        guard let daten = try? Data(contentsOf: datei) else {
            letzterInhalt = nil
            fehler = "config.json nicht lesbar"
            return
        }
        guard daten != letzterInhalt else { return }
        let erstes = letzterInhalt == nil
        letzterInhalt = daten
        do {
            let neu = try JSONDecoder().decode(Config.self, from: daten)
            let fremd = !erstes && neu != config
            config = neu
            if fremd { vonAussen() }
            alteFassungSichern(daten)
            fehler = nil
        } catch {
            fehler = "config.json fehlerhaft – letzte gültige Anordnung aktiv"
            NSLog("TouchDeck: \(error)")
        }
    }

    /// Vor dem ersten Schreiben im neuen Aufbau bleibt die alte Datei als Kopie erhalten.
    private func alteFassungSichern(_ daten: Data) {
        struct Kopf: Decodable { var version: Int }
        guard let alt = (try? JSONDecoder().decode(Kopf.self, from: daten))?.version, alt < Config.aktuelleVersion else { return }
        let kopie = datei.deletingLastPathComponent().appending(path: "config-v\(alt).json")
        if !FileManager.default.fileExists(atPath: kopie.path) { try? daten.write(to: kopie) }
    }

    /// Alle Layouts, Vorlagen und Einstellungen samt eigenen Symbolen in eine Datei; Zugangsdaten stehen nicht darin.
    func sichern(nach ziel: URL) throws {
        let daten = try Data(contentsOf: datei)
        guard var inhalt = try JSONSerialization.jsonObject(with: daten) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        var bilder: [String: String] = [:]
        _ = Self.symbole(inhalt) { pfad in
            if let bild = try? Data(contentsOf: URL(fileURLWithPath: pfad)) { bilder[pfad] = bild.base64EncodedString() }
            return pfad
        }
        if bilder.isEmpty { return try daten.write(to: ziel, options: .atomic) }
        inhalt["bilder"] = bilder
        try Self.json(inhalt).write(to: ziel, options: .atomic)
    }

    /// Ersetzt jeden Pfad eines eigenen Symbols, wo immer er steht.
    private static func symbole(_ wert: Any, _ neu: (String) -> String) -> Any {
        if let liste = wert as? [Any] { return liste.map { symbole($0, neu) } }
        guard let objekt = wert as? [String: Any] else { return wert }
        return Dictionary(uniqueKeysWithValues: objekt.map { schluessel, v in
            (schluessel, schluessel == "bild" && v is String ? neu(v as! String) : symbole(v, neu))
        })
    }

    private static func json(_ objekt: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: objekt, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Legt die mitgesicherten Symbole neben der Konfiguration ab und zeigt die Tasten darauf.
    func auspacken(_ daten: Data) throws -> Data {
        guard var inhalt = try JSONSerialization.jsonObject(with: daten) as? [String: Any],
              let bilder = inhalt.removeValue(forKey: "bilder") as? [String: String] else { return daten }
        let ordner = datei.deletingLastPathComponent().appending(path: "Icons")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        var pfade: [String: String] = [:]
        for (alt, kodiert) in bilder {
            guard let bild = Data(base64Encoded: kodiert) else { continue }
            // Nur der Dateiname zählt, damit nichts außerhalb des Ordners landet.
            let name = (alt as NSString).lastPathComponent
            let ziel = ordner.appending(path: name.hasPrefix("eigen-") ? name : "eigen-\(UUID().uuidString).\((name as NSString).pathExtension)")
            try bild.write(to: ziel, options: .atomic)
            pfade[alt] = ziel.path
        }
        return try Self.json(Self.symbole(inhalt) { pfade[$0] ?? $0 })
    }

    /// Ersetzt die Konfiguration durch eine Sicherung. Die bisherige bleibt daneben liegen.
    /// Gibt den Namen der Kopie zurück; wirft, wenn die Datei keine TouchDeck-Sicherung ist.
    @discardableResult func wiederherstellen(aus quelle: URL) throws -> String {
        struct Kopf: Decodable { var version: Int; var layouts: [Layout] }
        let daten = try Data(contentsOf: quelle)
        guard try !JSONDecoder().decode(Kopf.self, from: daten).layouts.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        _ = try JSONDecoder().decode(Config.self, from: daten)
        let kopie = "config-vor-laden.json"
        if let bisher = try? Data(contentsOf: datei) {
            try bisher.write(to: datei.deletingLastPathComponent().appending(path: kopie), options: .atomic)
        }
        try auspacken(daten).write(to: datei, options: .atomic)
        laden()
        return kopie
    }

    /// Änderung aus der App heraus. Bei fehlerhafter Datei passiert nichts.
    func aendern(_ block: (inout Config) -> Void) {
        laden()
        guard fehler == nil else { return }
        let vorher = config
        var neu = config
        block(&neu)
        speichern(neu)
        laden()
        if config != vorher { protokoll(vorher, config) }
    }

    private func speichern(_ neu: Config) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            let daten = try encoder.encode(neu)
            try daten.write(to: datei, options: .atomic)
            // Eigenes Schreiben ist keine Änderung von außen.
            letzterInhalt = daten
            config = neu
        } catch {
            fehler = "config.json nicht schreibbar"
            NSLog("TouchDeck: \(error)")
        }
    }
}
