import Foundation
import Testing
import TouchDeckKit

@MainActor private final class Zaehlwerk: Dienst {
    let kanal = Kanal()
    var laeuft = false, starts = 0
    init() { kanal.dienst = self }
    func laufen() async {
        (laeuft, starts) = (true, starts + 1)
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        laeuft = false
    }
    func ausfuehren(_ befehl: String, _ werte: [String: String]) async { kanal.veroeffentlichen([befehl: werte["wert"] ?? ""]) }
}

@MainActor @Test func dienstArbeitetNurMitZuschauern() async throws {
    let d = Zaehlwerk()
    // Im vollen Testlauf ist der Haupt-Thread belegt, deshalb auf die Bedingung warten.
    func bis(_ erfuellt: () -> Bool) async throws {
        for _ in 0..<1000 where !erfuellt() { try await Task.sleep(for: .milliseconds(10)) }
    }
    let a = Task { await d.kanal.zuschauen() }, b = Task { await d.kanal.zuschauen() }
    try await bis { d.laeuft }
    // Auch der zweite Zuschauer muss angekommen sein.
    try await Task.sleep(for: .milliseconds(100))
    #expect(d.laeuft && d.starts == 1)
    a.cancel()
    try await Task.sleep(for: .milliseconds(100))
    #expect(d.laeuft)
    b.cancel()
    try await bis { !d.laeuft }
    #expect(!d.laeuft)
    d.kanal.senden("setzen", ["wert": "7"])
    try await bis { !d.kanal.zustand.isEmpty }
    #expect(d.kanal.lesen([String: String].self) == ["setzen": "7"])
}

/// Das Backend eines Plugins darf keine Oberfläche zeichnen, sonst lässt es sich später nicht abtrennen.
/// AppKit ist erlaubt: Programme öffnet das Backend auf seinem Mac.
@Test func diensteSindOhneOberflaeche() throws {
    let plugins = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Plugins").standardizedFileURL
    let dateien = FileManager.default.enumerator(at: plugins, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
    let dienste = dateien.filter { $0.lastPathComponent.hasSuffix("Dienst.swift") }
    #expect(!dienste.isEmpty)
    for datei in dienste {
        let text = try String(contentsOf: datei, encoding: .utf8)
        #expect(!text.contains("import SwiftUI"), "\(datei.lastPathComponent)")
    }
}

@testable import TouchDeck
@testable import TeamsPlugin

/// Layouts früherer Versionen bleiben lesbar, und eine unbekannte Art geht beim Speichern nicht verloren.
@Test func kachelartBleibtEinfacherText() throws {
    let alt = Data(#"[{"typ":"synology"},{"typ":"uhr"},{"typ":"fremd.wert","werte":{"a":"1"}}]"#.utf8)
    let kacheln = try JSONDecoder().decode([Kachel].self, from: alt)
    #expect(kacheln.map(\.typ.rawValue) == ["synology", "uhr", "fremd.wert"])
    let neu = String(decoding: try JSONEncoder().encode(kacheln), as: UTF8.self)
    #expect(neu.contains(#""typ":"synology""#) && neu.contains(#""typ":"fremd.wert""#) && neu.contains(#""a":"1""#))
}

@MainActor @Test func nurRichtigBenanntePluginsWerdenAufgenommen() throws {
    let ordner = FileManager.default.temporaryDirectory.appending(path: "touchdeck-plugins-\(UUID())")
    defer { try? FileManager.default.removeItem(at: ordner) }
    try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    for name in ["libXPlugin.dylib", "libKit.dylib", "notizPlugin.dylib"] { try Data("x".utf8).write(to: ordner.appending(path: name)) }
    #expect(Plugins.dateien(in: ordner).map(\.lastPathComponent) == ["libXPlugin.dylib"])
    #expect(throws: (any Error).self) { try Plugins.hinzufuegen(ordner.appending(path: "libKit.dylib"), nach: ordner) }
    // Die Datei im Ordner selbst zu wählen, darf sie nicht löschen.
    let gemerkt = UserDefaults.standard.stringArray(forKey: "pluginsErlaubt")
    defer { UserDefaults.standard.set(gemerkt, forKey: "pluginsErlaubt") }
    try Plugins.hinzufuegen(ordner.appending(path: "libXPlugin.dylib"), nach: ordner)
    #expect(FileManager.default.fileExists(atPath: ordner.appending(path: "libXPlugin.dylib").path))
    // Gleicher Name, anderer Inhalt: anderer Abdruck, also neu zu erlauben.
    let vorher = Plugins.abdruck(ordner.appending(path: "libXPlugin.dylib"))
    try Data("y".utf8).write(to: ordner.appending(path: "libXPlugin.dylib"))
    #expect(Plugins.abdruck(ordner.appending(path: "libXPlugin.dylib")) != vorher)
}

@MainActor @Test func pluginVersionenUndOrdner() throws {
    let wurzel = FileManager.default.temporaryDirectory.appending(path: "touchdeck-ordner-\(UUID())")
    defer { try? FileManager.default.removeItem(at: wurzel) }
    let (sammel, app) = (wurzel.appending(path: "Plugins"), wurzel.appending(path: "App/PlugIns"))
    let resources = wurzel.appending(path: "App/Resources/Plugins")
    for o in [sammel, app, resources] { try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true) }
    try Data("1.00\n".utf8).write(to: resources.appending(path: "libXPlugin.version"))
    #expect(Plugins.version(app.appending(path: "libXPlugin.dylib")) == "1.00")
    #expect(Plugins.ersetzt("1.01", "1.00") && !Plugins.ersetzt("1.00", "1.00") && !Plugins.ersetzt("1.00", "1.10") && !Plugins.ersetzt(nil, "1.00"))

    try Data("x".utf8).write(to: sammel.appending(path: "libAltPlugin.dylib"))
    Plugins.ordnerAnlegen(in: sammel, mitgeliefert: app)
    Plugins.ordnerAnlegen(in: sammel, mitgeliefert: app)
    #expect(FileManager.default.fileExists(atPath: sammel.appending(path: "Eigene/libAltPlugin.dylib").path))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: sammel.appending(path: "Mitgeliefert").path) == app.path)
}

/// Ausgelagerte Kacheln behalten ihre Felder im Layout: nichts geht beim Weg durch das Plugin verloren.
@Test func alteFelderGehenDurchDasPlugin() {
    var k = Kachel(typ: "abfahrten", titel: "Los", farbe: "pink")
    (k.haltestelle, k.ziel, k.zielName, k.datum, k.uhrzeit) = ("h1", "z1", "Ziel", "2027-01-01", true)
    k.werte = ["eigen": "1"]
    k.kalender = ["a", "b"]
    var zurueck = k
    zurueck.daten = k.daten
    #expect(zurueck == k)
    #expect(k.daten.werte["haltestelle"] == "h1")
    var d = k.daten
    d.werte["ziel"] = nil
    d.werte["uhrzeit"] = nil
    zurueck.daten = d
    #expect(zurueck.ziel == nil && zurueck.uhrzeit == nil && zurueck.werte == ["eigen": "1"])
}

/// Die Wettereinstellungen aus der Zeit vor dem Plugin gehen nicht verloren.
@Test func altesWetterWirdUebernommen() throws {
    let alt = #"{"version": 1, "layouts": [{"id": "a", "name": "A", "bausteine": []}], "wetterOrt": "Kiel", "wetterTage": 5, "drohnenwetter": false, "flug": {"windRot": 40}}"#
    var json = try #require(JSONSerialization.jsonObject(with: Data(alt.utf8)) as? [String: Any])
    json["version"] = Config.aktuelleVersion
    let c = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: json))
    let w = try #require(c.pluginWerte["wetter"])
    #expect(w["ort"] == "Kiel" && w["tage"] == "5" && w["drohne"] == "0")
    let neu = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
    #expect(neu.pluginWerte["wetter"] == w)
}

/// Teams-Tasten aus der Zeit vor dem Plugin bleiben gleich; die Art kommt jetzt vom Plugin.
@MainActor @Test func tastenartVomPlugin() async throws {
    Plugins.anmelden(TeamsErweiterung())
    let alt = try JSONDecoder().decode(Taste.self, from: Data(#"{"art": "teams", "ziel": "auflegen"}"#.utf8))
    #expect(alt.art.rawValue == "teams" && Tastenart(alt.art)?.name == "Teams")
    #expect(Modul(Tastenart(rawValue: "teams"))?.name == "Microsoft Teams")
    let p = try #require(Plugins.fuer(alt.art))
    #expect(p.tasteBild("teams", alt.daten).symbol == "phone.down.fill")
    #expect(alt.kurz == "Teams: auflegen")
    let folge = Tastenart.allCases.map(\.rawValue)
    #expect(folge.firstIndex(of: "teams")! == folge.firstIndex(of: "medien")! + 1)
    let zurueck = try JSONDecoder().decode(Taste.self, from: JSONEncoder().encode(alt))
    #expect(zurueck == alt)
}

/// Client-ID, Reiter und Playlist aus der Zeit vor dem Spotify-Plugin gehen nicht verloren.
@Test func altesSpotifyWirdUebernommen() throws {
    let alt = #"{"version": 1, "layouts": [{"id": "a", "name": "A", "bausteine": []}], "spotifyClientID": "abc"}"#
    var json = try #require(JSONSerialization.jsonObject(with: Data(alt.utf8)) as? [String: Any])
    json["version"] = Config.aktuelleVersion
    let c = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(c.pluginWerte["spotify"] == ["clientID": "abc"])

    var k = Kachel(typ: "spotify")
    k.reiter = ["alben", "suche"]
    var zurueck = Kachel(typ: "spotify")
    zurueck.daten = k.daten
    #expect(zurueck == k)

    let taste = Taste(art: .spotify, ziel: "playlist", playlist: "spotify:playlist:x")
    var neu = Taste(art: .spotify)
    neu.daten = taste.daten
    #expect(neu == taste)
}
