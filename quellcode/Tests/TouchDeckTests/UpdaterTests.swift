import CryptoKit
import Foundation
import Testing
@testable import TouchDeck

@Test func versionsvergleich() {
    #expect(Updater.neuer("v0.51.0", als: "0.50.4"))
    #expect(Updater.neuer("v0.100.0", als: "0.99.9"))
    #expect(!Updater.neuer("v0.50.4", als: "0.50.4"))
    #expect(!Updater.neuer("v0.9.0", als: "0.50.4"))
}

/// Der Helfer tauscht die App; `open` wird dabei nur mitgeschrieben.
@Test func updateTauschtDieApp() throws {
    let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("tausch \(UUID().uuidString)")
    let alt = ordner.appendingPathComponent("Programme/TouchDeck.app")
    let neu = ordner.appendingPathComponent("Laden/TouchDeck.app")
    for (app, inhalt) in [(alt, "alt"), (neu, "neu")] {
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try inhalt.write(to: app.appendingPathComponent("stand"), atomically: true, encoding: .utf8)
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-c", "open() { :; }\n" + Updater.tausch, "tausch", "999999", alt.path, neu.path]
    try p.run()
    p.waitUntilExit()
    #expect(try String(contentsOf: alt.appendingPathComponent("stand"), encoding: .utf8) == "neu")
    #expect(!FileManager.default.fileExists(atPath: neu.path + ".alt"))
    try FileManager.default.removeItem(at: ordner)
}

/// Nur auf Wunsch (TOUCHDECK_NETZTEST=1): lädt das echte Release.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOUCHDECK_NETZTEST"] != nil))
@MainActor func echtesReleaseLaden() async throws {
    let release = try await Updater.neuestes()
    let app = try await Updater.vorbereiten(release, kennung: "com.haukedressler.touchdeck")
    print("geladen: \(release.tag_name) \(app.path)")
}

@Test func pluginAngebote() {
    func a(_ datei: String, _ version: String, ab: String = "4.23") -> PluginUpdate.Angebot {
        .init(datei: datei, name: datei, version: version, ab: ab, sha256: "", neu: "")
    }
    let vorhanden = ["a": "1.12", "b": "1.00", "c": "1.00"]
    let angebote = [a("a", "1.13"), a("b", "1.00"), a("c", "1.01", ab: "4.30"), a("fremd", "2.00")]
    #expect(PluginUpdate.passend(angebote, vorhanden: vorhanden, app: "4.23").map(\.datei) == ["a"])
    #expect(PluginUpdate.passend(angebote, vorhanden: vorhanden, app: "4.23", abgelehnt: ["a": "1.13"]).isEmpty)
    #expect(PluginUpdate.passend(angebote, vorhanden: vorhanden, app: "4.30").map(\.datei) == ["a", "c"])
}

/// Braucht eine gebaute, signierte App in `build/` (nach `./build.sh`).
private let gebauteApp = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appending(path: "../../build/TouchDeck.app").standardizedFileURL

@Test(.enabled(if: PluginUpdate.eigenesZertifikat(gebauteApp) != nil))
func pluginUpdateLadenUndPruefen() async throws {
    let zertifikat = try #require(PluginUpdate.eigenesZertifikat(gebauteApp))
    let dateien = FileManager.default
    let ordner = dateien.temporaryDirectory.appending(path: "plugin \(UUID().uuidString)")
    let quelle = ordner.appending(path: "quelle"), ziel = ordner.appending(path: "ziel"), name = "libSpotifyPlugin.dylib"
    try dateien.createDirectory(at: quelle, withIntermediateDirectories: true)
    defer { try? dateien.removeItem(at: ordner) }
    let original = gebauteApp.appending(path: "Contents/PlugIns/" + name)
    try dateien.copyItem(at: original, to: quelle.appending(path: name))
    func summe(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    var daten = try Data(contentsOf: original)
    var angebot = PluginUpdate.Angebot(datei: name, name: "Spotify", version: "9.00", ab: "1.00", sha256: summe(daten), neu: "")
    try await PluginUpdate.laden(angebot, basis: quelle, nach: ziel, zertifikat: zertifikat)
    #expect(PluginUpdate.signiert(ziel.appending(path: name), mit: zertifikat))
    #expect(try String(contentsOf: ziel.appending(path: "libSpotifyPlugin.version"), encoding: .utf8) == "9.00\n")
    // Verändert: Auch mit passender Prüfsumme darf die Datei nicht durch.
    daten[daten.count / 2] ^= 0xFF
    try daten.write(to: quelle.appending(path: name))
    angebot.sha256 = summe(daten)
    await #expect(throws: (any Error).self) {
        try await PluginUpdate.laden(angebot, basis: quelle, nach: ziel, zertifikat: zertifikat)
    }
    #expect(PluginUpdate.signiert(ziel.appending(path: name), mit: zertifikat))
}
