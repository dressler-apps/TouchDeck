import CryptoKit
import SwiftUI

/// Lädt die mitgelieferten Plugins aus `Contents/PlugIns` der App. Fremde Ordner werden noch nicht gelesen.
@MainActor
enum Plugins {
    private(set) static var geladen: [String: TouchDeckPlugin] = [:]
    /// Alle gefundenen Plugin-Dateien, für die Verwaltung in den Einstellungen.
    private(set) static var eintraege: [Eintrag] = []

    struct Eintrag: Identifiable {
        var datei: URL
        var mitgeliefert: Bool
        var name: String
        var hinweis: String
        var version: String?
        /// Kennung, wenn geladen.
        var kennung: String?
        /// Kennungen dessen, was die Datei mitbringt.
        var teile: [String] = []
        /// Liegt im eigenen Ordner, wartet aber noch auf die Zustimmung.
        var gesperrt = false
        var id: String { datei.path }
    }

    /// Selbst hinzugefügte Plugins. Geladen wird nur, was mit genau diesem Inhalt erlaubt wurde.
    static let sammelordner = URL.applicationSupportDirectory.appending(path: "TouchDeck/Plugins")
    static let eigenerOrdner = sammelordner.appending(path: "Eigene")
    private static let erlaubtSchluessel = "pluginsErlaubt"

    /// Muss vor dem ersten Lesen der Konfiguration laufen, damit Menü und Module vollständig sind.
    static func einrichten(eigenerOrdner: URL = eigenerOrdner,
                           aktualisiert: URL = PluginUpdate.ordner,
                           erlaubt: Set<String> = Set(UserDefaults.standard.stringArray(forKey: erlaubtSchluessel) ?? [])) {
        guard eintraege.isEmpty else { return }
        func darf(_ datei: URL) -> Bool { abdruck(datei).map(erlaubt.contains) ?? false }
        var eigene = dateien(in: eigenerOrdner)
        let zertifikat = PluginUpdate.eigenesZertifikat()
        for mitgeliefert in dateien(in: ordner) {
            let name = mitgeliefert.lastPathComponent
            // Ein geladenes Update tritt an die Stelle des mitgelieferten, wenn es neuer und wie die App signiert ist.
            var datei = mitgeliefert
            let neuer = aktualisiert.appending(path: name)
            if let zertifikat, ersetzt(version(neuer), version(mitgeliefert)), PluginUpdate.signiert(neuer, mit: zertifikat) {
                datei = neuer
            }
            var eingebaut = version(datei)
            // Höchstens eine Fassung je Name wird geladen, sonst gäbe es ihre Typen doppelt.
            let gleiche = eigene.first { $0.lastPathComponent == name }
            eigene.removeAll { $0.lastPathComponent == name }
            guard let gleiche else {
                // Lässt sich das Update nicht laden, gilt wieder das mitgelieferte.
                if !aufnehmen(datei, mitgeliefert: true) && datei != mitgeliefert {
                    aufnehmen(mitgeliefert, mitgeliefert: true)
                }
                continue
            }
            eingebaut = version(datei)
            if darf(gleiche), ersetzt(version(gleiche), eingebaut), aufnehmen(gleiche, mitgeliefert: false) {
                eintraege.append(Eintrag(datei: datei, mitgeliefert: true, name: name, hinweis: "ersetzt durch eigene", version: eingebaut))
            } else {
                aufnehmen(datei, mitgeliefert: true)
                eintraege.append(Eintrag(datei: gleiche, mitgeliefert: false, name: name,
                                         hinweis: darf(gleiche) ? "nicht benutzt: nicht neuer als die mitgelieferte" : "noch nicht erlaubt oder geändert",
                                         version: version(gleiche), gesperrt: !darf(gleiche)))
            }
        }
        for datei in eigene {
            if darf(datei) {
                aufnehmen(datei, mitgeliefert: false)
            } else {
                eintraege.append(Eintrag(datei: datei, mitgeliefert: false, name: datei.lastPathComponent,
                                         hinweis: "noch nicht erlaubt oder geändert", version: version(datei), gesperrt: true))
            }
        }
    }

    /// Eine eigene Fassung tritt nur an die Stelle einer mitgelieferten, wenn sie eine höhere Version nennt.
    static func ersetzt(_ eigene: String?, _ mitgeliefert: String?) -> Bool {
        guard let eigene else { return false }
        return Updater.neuer(eigene, als: mitgeliefert ?? "0")
    }

    /// Die Version steht neben der Bibliothek, bei mitgelieferten in den Resources der App; lesbar ohne zu laden.
    static func version(_ datei: URL) -> String? {
        let name = datei.deletingPathExtension().lastPathComponent + ".version"
        let orte = [datei.deletingLastPathComponent().appending(path: name),
                    datei.deletingLastPathComponent().appending(path: "../Resources/Plugins/" + name).standardizedFileURL]
        return orte.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Version des geladenen Plugins mit dieser Kennung; `nil` bei fest eingebauten Funktionen.
    static func version(kennung: String) -> String? { eintraege.first { $0.kennung == kennung || $0.teile.contains(kennung) }?.version }

    /// Name des Sammel-Plugins, zu dem ein Teil gehört.
    private(set) static var sammlung: [String: String] = [:]

    @discardableResult
    private static func aufnehmen(_ datei: URL, mitgeliefert: Bool) -> Bool {
        var eintrag = Eintrag(datei: datei, mitgeliefert: mitgeliefert, name: datei.lastPathComponent, hinweis: "", version: version(datei))
        var geklappt = false
        do {
            let p = try laden(datei)
            let teile = p.teile.isEmpty ? [p] : p.teile
            // Ein fremdes Plugin darf kein vorhandenes ersetzen.
            if let vergeben = teile.first(where: { t in geladen[t.kennung] != nil || (!mitgeliefert && Modul.allCases.contains { $0.rawValue == t.kennung }) }) {
                eintrag.hinweis = "nicht benutzt: Kennung „\(vergeben.kennung)“ ist vergeben"
            } else {
                for t in teile {
                    anmelden(t)
                    if !p.teile.isEmpty { sammlung[t.kennung] = p.name }
                }
                (eintrag.name, eintrag.hinweis, eintrag.kennung, geklappt) = (p.name, "geladen", p.kennung, true)
                eintrag.teile = teile.map(\.kennung)
            }
        } catch {
            eintrag.hinweis = error.localizedDescription
            NSLog("TouchDeck Plugin: %@: %@", datei.lastPathComponent, error.localizedDescription)
        }
        eintraege.append(eintrag)
        return geklappt
    }

    /// Ein Ordner für alles: „Eigene“ und eine Verknüpfung „Mitgeliefert“ in die App.
    static func ordnerAnlegen(in sammel: URL = sammelordner, mitgeliefert: URL? = Bundle.main.builtInPlugInsURL) {
        let dateien = FileManager.default, eigene = sammel.appending(path: "Eigene")
        try? dateien.createDirectory(at: eigene, withIntermediateDirectories: true)
        // Bis 3.80 lagen eigene direkt im Sammelordner.
        for alt in (try? dateien.contentsOfDirectory(at: sammel, includingPropertiesForKeys: nil)) ?? []
        where ["dylib", "version"].contains(alt.pathExtension) {
            try? dateien.moveItem(at: alt, to: eigene.appending(path: alt.lastPathComponent))
        }
        guard let mitgeliefert else { return }
        let link = sammel.appending(path: "Mitgeliefert")
        let bisher = try? dateien.destinationOfSymbolicLink(atPath: link.path)
        guard bisher != mitgeliefert.path else { return }
        // Nur eine Verknüpfung wird ersetzt, nie ein echter Ordner.
        if bisher != nil { try? dateien.removeItem(at: link) }
        try? dateien.createSymbolicLink(atPath: link.path, withDestinationPath: mitgeliefert.path)
    }

    static func dateien(in ordner: URL) -> [URL] {
        let alle = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        return alle.filter { $0.lastPathComponent.hasPrefix("lib") && $0.lastPathComponent.hasSuffix("Plugin.dylib") }
            .sorted { $0.path < $1.path }
    }

    static func abdruck(_ datei: URL) -> String? {
        (try? Data(contentsOf: datei)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
    }

    private static func merken(_ datei: URL) {
        guard let abdruck = abdruck(datei) else { return }
        let erlaubt = UserDefaults.standard.stringArray(forKey: erlaubtSchluessel) ?? []
        UserDefaults.standard.set(Array(Set(erlaubt + [abdruck])), forKey: erlaubtSchluessel)
    }

    /// Erlaubt eine Datei im eigenen Ordner; geladen wird sie beim nächsten Start.
    static func erlauben(_ datei: URL) {
        merken(datei)
        if let i = eintraege.firstIndex(where: { $0.datei == datei }) {
            (eintraege[i].gesperrt, eintraege[i].hinweis) = (false, "wird nach dem Neustart geladen")
        }
    }

    static func hinzufuegen(_ quelle: URL, nach ordner: URL = eigenerOrdner) throws {
        let name = quelle.lastPathComponent
        guard name.hasPrefix("lib"), name.hasSuffix("Plugin.dylib") else {
            throw Fehler(errorDescription: "Ein Plugin heißt „lib…Plugin.dylib“.")
        }
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let ziel = ordner.appending(path: name)
        // Wer die Datei im eigenen Ordner wählt, erlaubt sie nur.
        if quelle.resolvingSymlinksInPath().path != ziel.resolvingSymlinksInPath().path {
            // Erst löschen und neu anlegen: Ein geladenes Programmstück darf nicht überschrieben werden.
            try? FileManager.default.removeItem(at: ziel)
            try FileManager.default.copyItem(at: quelle, to: ziel)
            // Die Versionsdatei daneben reist mit; ohne sie bleibt keine alte stehen.
            let (von, nach) = (versionsdatei(quelle), versionsdatei(ziel))
            try? FileManager.default.removeItem(at: nach)
            try? FileManager.default.copyItem(at: von, to: nach)
        }
        erlauben(ziel)
        if !eintraege.contains(where: { $0.datei.path == ziel.path }) {
            eintraege.append(Eintrag(datei: ziel, mitgeliefert: false, name: name, hinweis: "wird nach dem Neustart geladen"))
        }
    }

    private static func versionsdatei(_ datei: URL) -> URL { datei.deletingPathExtension().appendingPathExtension("version") }

    /// Legt die Datei in den Papierkorb; was schon geladen ist, bleibt bis zum Beenden.
    static func entfernen(_ datei: URL) throws {
        try FileManager.default.trashItem(at: datei, resultingItemURL: nil)
        try? FileManager.default.trashItem(at: versionsdatei(datei), resultingItemURL: nil)
        eintraege.removeAll { $0.datei == datei }
    }

    /// Wie die Plugins ihr Gerät nennen, ohne das ihre Kacheln nichts tun.
    static var geraetName: String { mitGeraet.first?.geraetName ?? "Gerät" }
    static var geraetFehlt: Bool { mitGeraet.contains { $0.geraetFehlt } }
    private static var mitGeraet: [TouchDeckPlugin] {
        geladen.keys.sorted().compactMap { geladen[$0] }.filter { $0.kacheln.contains(where: \.brauchtGeraet) }
    }

    /// Überschrift der Ersatzwahl; `nil`: Diese Kachelart wird nie ersetzt.
    static func ersatzTitel(_ typ: Kachel.Typ) -> String? {
        guard let art = Verzeichnis.kachel(typ) else { return nil }
        if case let .beiAusfall(titel) = art.ersatz { return titel }
        // Plugins vor Schnittstelle 9 kennen nur „braucht das Gerät“.
        return art.ersatz == .offen && art.brauchtGeraet ? "Ohne \(fuer(typ)?.geraetName ?? "Gerät")" : nil
    }

    static func ausgefallen(_ typ: Kachel.Typ) -> Bool {
        ersatzTitel(typ) != nil && fuer(typ)?.ausgefallen(typ.rawValue) == true
    }

    /// Fertige Anordnungen aller eingeschalteten Plugins.
    static func vorlagen(hochkant: Bool, _ config: Config) -> [PluginVorlage] {
        geladen.keys.sorted().filter { config.aktiv(Modul(rawValue: $0)) }.flatMap { geladen[$0]?.vorlagen(hochkant: hochkant) ?? [] }
    }

    static func befehle(_ config: Config) -> [PluginBefehl] {
        geladen.keys.sorted().filter { config.aktiv(Modul(rawValue: $0)) }.flatMap { geladen[$0]?.befehle ?? [] }
    }

    static func nachricht(_ name: String) {
        for p in geladen.values { _ = p.nachricht(name, [:]) }
    }

    /// Was Plugins vom Bearbeiten sehen und dort ändern dürfen.
    static func editorVerbinden(_ editor: LayoutEditor) {
        Wirt.bearbeitet = { [weak editor] in editor?.aktiv ?? false }
        Wirt.gewaehlt = { [weak editor] in editor?.gewaehlt }
        Wirt.layoutKennung = { [weak editor] in editor?.layout.id ?? "" }
        Wirt.bearbeiten = { [weak editor] id in editor?.beginnen(id) }
        Wirt.kachelDaten = { [weak editor] id in editor?.layout.bausteine.first { $0.id == id }?.kachel.daten }
        Wirt.kachelSetzen = { [weak editor] id, daten in
            guard let editor, var b = editor.layout.bausteine.first(where: { $0.id == id }) else { return }
            b.kachel.daten = daten
            editor.setzen(b)
        }
    }

    /// Globale Werte der Plugins liegen in der Konfiguration.
    static func werteVerbinden(_ store: ConfigStore) {
        var angeglichen = store.config
        angeglichen.sammlungenAngleichen(sammlung)
        if angeglichen.ohneModule != store.config.ohneModule { store.aendern { $0.ohneModule = angeglichen.ohneModule } }
        Wirt.favoriten = { store.config.favoriten }
        Wirt.favoritWechseln = { v in
            store.aendern { c in
                if c.favoriten.contains(v) { c.favoriten.removeAll { $0 == v } } else { c.favoriten.append(v) }
            }
        }
        Wirt.zuletzt = { store.config.zuletzt }
        Wirt.zuletztMerken = { neu in
            store.aendern { c in c.zuletzt = Array((neu + c.zuletzt.filter { !neu.contains($0) }).prefix(40)) }
        }
        Wirt.kacheln = { store.config.moeglicheKacheln.filter { store.config.angebot($0.typ) }.map { ($0.typ.rawValue, $0.daten) } }
        Wirt.imLayout = {
            let layout = store.gezeigt
            var tasten: [TasteDaten] = []
            func sammeln(_ t: Taste) {
                tasten.append(t.daten)
                t.tasten?.values.forEach(sammeln)
                t.schritte?.forEach(sammeln)
            }
            layout.tasten?.forEach { $0.values.forEach(sammeln) }
            layout.kacheln.compactMap(\.taste).forEach(sammeln)
            return (layout.kacheln.map(\.daten), tasten)
        }
        Wirt.frage = { name, werte in
            switch name {
            case "version": return ["version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""]
            case "oeffnen":
                guard let ziel = werte["ziel"] else { return nil }
                Oeffnen.ausfuehren(ziel)
                return [:]
            default: return nil
            }
        }
        Wirt.werte = { store.config.pluginWerte[$0] ?? [:] }
        Wirt.werteSetzen = { kennung, werte in store.aendern { $0.pluginWerte[kennung] = werte } }
    }

    /// Das Plugin, das eine Tastenart mitbringt.
    static func fuer(_ art: Taste.Art) -> TouchDeckPlugin? { Verzeichnis.taste(art.rawValue).flatMap { geladen[$0.modul] } }

    /// Nach jeder Änderung: Wer ein- oder ausgeschaltet wurde, fängt an oder hört auf.
    static func schalten(_ config: Config) {
        for p in geladen.values {
            let an = config.aktiv(Modul(rawValue: p.kennung))
            if zustand[p.kennung] != an {
                zustand[p.kennung] = an
                p.eingeschaltet(an)
            }
        }
    }
    private static var zustand: [String: Bool] = [:]

    static func takt(_ typen: Set<String>) {
        for p in geladen.values { p.takt(typen) }
    }

    static func anmelden(_ plugin: TouchDeckPlugin) {
        geladen[plugin.kennung] = plugin
        Verzeichnis.anmelden(plugin.kennung, name: plugin.name, kacheln: plugin.kacheln, grundstock: plugin.grundstock, tasten: plugin.tasten,
                           vorlagen: plugin.vorlagen(hochkant: false))
    }

    static func fuer(_ typ: Kachel.Typ) -> TouchDeckPlugin? { Verzeichnis.modul(typ).flatMap { geladen[$0] } }

    /// In der App `Contents/PlugIns`; bei `swift run` liegen die Bibliotheken neben dem Programm.
    static var ordner: URL {
        Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.builtInPlugInsURL ?? Bundle.main.bundleURL
            : Bundle.main.bundleURL
    }

    static subscript(_ kennung: String) -> TouchDeckPlugin? { geladen[kennung] }

    static func laden(aus ordner: URL) -> (plugins: [String: TouchDeckPlugin], fehler: [String]) {
        var plugins: [String: TouchDeckPlugin] = [:]
        var fehler: [String] = []
        for datei in dateien(in: ordner) {
            do {
                let p = try laden(datei)
                for t in p.teile.isEmpty ? [p] : p.teile { plugins[t.kennung] = t }
            } catch {
                fehler.append("\(datei.lastPathComponent): \(error.localizedDescription)")
                NSLog("TouchDeck Plugin: %@", fehler.last ?? "")
            }
        }
        return (plugins, fehler)
    }

    private struct Fehler: LocalizedError {
        var errorDescription: String?
    }

    private static func laden(_ datei: URL) throws -> TouchDeckPlugin {
        guard let h = dlopen(datei.path, RTLD_NOW) else { throw Fehler(errorDescription: String(cString: dlerror())) }
        typealias Stand = @convention(c) () -> Int32
        typealias Erzeugen = @convention(c) () -> UnsafeMutableRawPointer
        // Die Einstiege tragen den Namen der Bibliothek („libXyPlugin.dylib“ → „XyPlugin“).
        let name = String(datei.deletingPathExtension().lastPathComponent.dropFirst(3))
        guard let stand = dlsym(h, "touchDeckSchnittstelle_" + name), let erzeugen = dlsym(h, "touchDeck_" + name) else {
            throw Fehler(errorDescription: "ist kein TouchDeck-Plugin")
        }
        // Erst die Fassung prüfen: Ein unpassendes Plugin darf gar nicht erst etwas bauen.
        let fassung = unsafeBitCast(stand, to: Stand.self)()
        guard (TouchDeckPlugin.mindestens...TouchDeckPlugin.schnittstelle).contains(fassung) else {
            throw Fehler(errorDescription: "passt nicht zu dieser Version (Schnittstelle \(fassung))")
        }
        let objekt = Unmanaged<AnyObject>.fromOpaque(unsafeBitCast(erzeugen, to: Erzeugen.self)()).takeRetainedValue()
        guard let plugin = objekt as? TouchDeckPlugin else {
            throw Fehler(errorDescription: "benutzt eine andere TouchDeckKit-Bibliothek")
        }
        return plugin
    }
}

extension Kachel {
    /// Felder aus der Zeit vor den Plugins; sie bleiben so im Layout, ein Plugin sieht sie unter `werte`.
    private static var alteFelder: [(name: String, pfad: WritableKeyPath<Kachel, String?>)] {
        [("datum", \.datum), ("haltestelle", \.haltestelle), ("ziel", \.ziel), ("zielName", \.zielName),
         ("haupt", \.haupt), ("zweit", \.zweit), ("entitaet", \.entitaet)]
    }

    /// Was ein Plugin von den Einstellungen der Kachel sieht.
    var daten: KachelDaten {
        get {
            var w = werte ?? [:]
            for f in Self.alteFelder { w[f.name] = self[keyPath: f.pfad] }
            w["uhrzeit"] = uhrzeit == true ? "1" : nil
            w["sq"] = sq?.json
            w["kalender"] = kalender?.joined(separator: "\n")
            w["reiter"] = reiter?.joined(separator: "\n")
            w["laufwerke"] = laufwerke?.joined(separator: "\n")
            return KachelDaten(titel: titel, warnTage: warnTage, datei: datei, darstellung: darstellung, farbe: farbe, werte: w)
        }
        set {
            (titel, warnTage, datei, darstellung, farbe) = (newValue.titel, newValue.warnTage, newValue.datei, newValue.darstellung, newValue.farbe)
            var w = newValue.werte
            for f in Self.alteFelder { self[keyPath: f.pfad] = w.removeValue(forKey: f.name) }
            uhrzeit = w.removeValue(forKey: "uhrzeit") == nil ? nil : true
            sq = w.removeValue(forKey: "sq").flatMap(JSONWert.init(json:))
            kalender = w.removeValue(forKey: "kalender").map { $0.split(separator: "\n").map(String.init) }
            reiter = w.removeValue(forKey: "reiter").map { $0.split(separator: "\n").map(String.init) }
            laufwerke = w.removeValue(forKey: "laufwerke").map { $0.split(separator: "\n").map(String.init) }
            werte = w.isEmpty ? nil : w
        }
    }
}

/// Eine Kachel, die von einem Plugin kommt.
struct PluginKachel: View {
    var kachel: Kachel

    var body: some View {
        if let p = Plugins.fuer(kachel.typ) {
            p.kachel(kachel.typ.rawValue, kachel.daten).modifier(Kachelschrift(typ: kachel.typ.rawValue))
        } else {
            PluginFehlt(name: kachel.typ.rawValue)
        }
    }
}

/// Steht anstelle einer Kachel, deren Plugin nicht geladen ist. Die Einstellungen der Kachel bleiben erhalten.
struct PluginFehlt: View {
    @Environment(\.u) private var u
    var name: String

    var body: some View {
        Glas(ausrichtung: .center) {
            Text("Plugin „\(name)“ fehlt").schrift(u, 1.7).foregroundStyle(Theme.gedimmt)
        }
    }
}

extension Taste {
    /// Was ein Plugin von der Belegung sieht.
    var daten: TasteDaten {
        get {
            var w = werte ?? [:]
            w["playlist"] = playlist
            w["sq"] = sq?.json
            w["befehl"] = befehl
            w["grad"] = grad.map { String($0) }
            w["stufe"] = stufe.map { String($0) }
            w["ziele"] = ziele?.joined(separator: "\n")
            return TasteDaten(typ: art.rawValue, titel: titel, ziel: ziel, werte: w)
        }
        set {
            var w = newValue.werte
            if let typ = newValue.typ { art = Art(rawValue: typ) }
            playlist = w.removeValue(forKey: "playlist")
            sq = w.removeValue(forKey: "sq").flatMap(JSONWert.init(json:))
            befehl = w.removeValue(forKey: "befehl")
            grad = w.removeValue(forKey: "grad").flatMap(Double.init)
            stufe = w.removeValue(forKey: "stufe").flatMap(Double.init)
            ziele = w.removeValue(forKey: "ziele").map { $0.split(separator: "\n").map(String.init) }
            (titel, ziel, werte) = (newValue.titel, newValue.ziel, w.isEmpty ? nil : w)
        }
    }
}

extension Baustein {
    static func aus(_ vorlage: [VorlageBaustein]) -> [Baustein] {
        vorlage.map { v in
            var kachel = Kachel(typ: Kachel.Typ(v.typ))
            kachel.daten = v.daten
            return Baustein(x: v.x, y: v.y, w: v.w, h: v.h, kachel: kachel)
        }
    }
}

extension Layout {
    init(_ v: PluginVorlage) {
        self.init(name: v.name, format: v.hochkant ? Layout.hochkant : nil, bausteine: Baustein.aus(v.bausteine))
    }
}
