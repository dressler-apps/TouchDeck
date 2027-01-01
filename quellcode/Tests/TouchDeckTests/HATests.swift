import Foundation
import Testing
@testable import TouchDeck
@testable import HomeAssistantPlugin
import TouchDeckKit
@testable import MesswertePlugin

@Test func websocketAdresse() {
    #expect(HomeAssistant.websocket("homeassistant.local:8123")?.absoluteString == "ws://homeassistant.local:8123/api/websocket")
    #expect(HomeAssistant.websocket(" https://ha.example.org/lovelace ")?.absoluteString == "wss://ha.example.org/api/websocket")
    #expect(HomeAssistant.websocket("") == nil)
}

@Test func anzeigeAusZustand() throws {
    let temp = try #require(HAAnzeige("sensor.wohnzimmer", HAZustand(wert: "21.42", einheit: "°C"), darstellung: nil))
    #expect(temp.form == .ring && temp.text == "21,4°" && temp.ton == .temperatur)
    let tuer = try #require(HAAnzeige("binary_sensor.haustuer", HAZustand(wert: "off", art: "door"), darstellung: nil))
    #expect(tuer.form == .status && tuer.text == "zu" && tuer.ton == .gruen)
    // Ein Licht wird nicht von selbst zum Schalter.
    #expect(HAAnzeige("light.flur", HAZustand(wert: "on"), darstellung: nil)?.form == .status)
    #expect(HAAnzeige("light.flur", HAZustand(wert: "on"), darstellung: "schalter")?.form == .schalter)
    #expect(HAAnzeige("sensor.x", HAZustand(wert: "unavailable"), darstellung: nil) == nil)
}

/// Gegen einen nachgebildeten Server; läuft nur, wenn TOUCHDECK_HA_TEST gesetzt ist.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["TOUCHDECK_HA_TEST"] != nil))
func verbindungZumTestserver() async throws {
    let ha = HomeAssistant()
    ha.verbinden(try #require(ProcessInfo.processInfo.environment["TOUCHDECK_HA_TEST"]), token: "test")
    for _ in 0..<50 where ha.zustaende["sensor.a"]?.wert != "2" { try await Task.sleep(for: .milliseconds(100)) }
    #expect(ha.verbunden)
    #expect(ha.zustaende["sensor.a"]?.wert == "2")
    ha.verbinden(ProcessInfo.processInfo.environment["TOUCHDECK_HA_TEST"]!, token: "falsch")
    for _ in 0..<50 where ha.meldung != "Token abgelehnt" { try await Task.sleep(for: .milliseconds(100)) }
    #expect(ha.meldung == "Token abgelehnt")
    ha.trennen()
}

@Test func antippenJeBereich() {
    #expect(HomeAssistant.dienst("light.flur")?.service == "toggle")
    #expect(HomeAssistant.dienst("scene.abend")?.service == "turn_on")
    #expect(HomeAssistant.dienst("input_button.x")?.service == "press")
    for id in ["sensor.x", "lock.haustuer", "cover.garage", "alarm_control_panel.haus", ""] {
        #expect(HomeAssistant.dienst(id) == nil)
    }
}

@Test func tokenNurFuerDasEigeneKonto() throws {
    let datei = FileManager.default.temporaryDirectory.appending(path: "touchdeck-token-\(UUID())")
    defer { try? FileManager.default.removeItem(at: datei) }
    #expect(Zugang.speichern("abc.DEF-1_2", in: datei))
    #expect(Zugang.speichern("neu", in: datei))
    #expect(Zugang.lesen(datei) == "neu")
    #expect(try FileManager.default.attributesOfItem(atPath: datei.path)[.posixPermissions] as? Int == 0o600)
}

/// Nachgebildeter Anmeldeweg von Home Assistant mit Zwei-Faktor-Abfrage.
@Test func anmeldenMitBenutzerUndCode() async {
    let senden: HAAnmeldung.Senden = { pfad, felder, _ in
        let antwort: String
        switch (pfad, felder["password"], felder["code"], felder["grant_type"]) {
        case ("/auth/login_flow", _, _, _): antwort = #"{"type":"form","flow_id":"a1","step_id":"init"}"#
        case (_, "richtig", _, _): antwort = #"{"type":"form","step_id":"mfa","errors":{}}"#
        case (_, "falsch", _, _): antwort = #"{"type":"form","step_id":"init","errors":{"base":"invalid_auth"}}"#
        case (_, _, "123456", _): antwort = #"{"type":"create_entry","result":"c0de"}"#
        case ("/auth/token", _, _, "authorization_code"): antwort = #"{"refresh_token":"r","access_token":"z"}"#
        case ("/auth/token", _, _, "refresh_token"): antwort = #"{"access_token":"frisch"}"#
        default: return nil
        }
        return (200, Data(antwort.utf8))
    }
    #expect(await HAAnmeldung.anmelden(benutzer: "a", passwort: "falsch", senden) == .fehler("Benutzer oder Passwort falsch"))
    #expect(await HAAnmeldung.anmelden(benutzer: "a", passwort: "richtig", senden) == .code(ablauf: "a1"))
    #expect(await HAAnmeldung.bestaetigen(ablauf: "a1", code: "123456", senden) == .fertig("r"))
    #expect(await HAAnmeldung.zugriff(HAAnmeldung.vorsatz + "r", senden) == .token("frisch"))
    #expect(await HAAnmeldung.zugriff("langlebig", senden) == .token("langlebig"))
    #expect(await HAAnmeldung.zugriff(HAAnmeldung.vorsatz + "r", { _, _, _ in (400, Data()) }) == .abgelehnt)
}

@Test func sensorenJeChip() {
    #expect(Messwerte.sensoren("Apple M5 Max").cpu.first == "Tp00")
    #expect(Messwerte.sensoren("Apple M1").gpu == ["Tg05", "Tg0D", "Tg0L", "Tg0T"])
    #expect(Messwerte.sensoren("Apple M9").cpu.count > Messwerte.sensoren("Apple M5").cpu.count)
}

@Test func neueInstallationOhnePersoenliches() {
    let c = Config.erststart
    #expect(c.layouts.count == 1 && c.bildschirm == nil && c.pluginWerte["wetter"]?["drohne"] == "0")
    #expect(c.moduleAus == Set(Modul.allCases))
    #expect(!c.tastenarten(schritt: false).contains { [Tastenart.ha, .sq, .spotify, Tastenart(rawValue: "teams")].contains($0) })
    #expect(Config.ortDerZeitzone("America/New_York") == "New York" && Config.ortDerZeitzone("GMT").isEmpty)
    // Alle Bausteine liegen im Raster und verdecken sich nicht, alle Programme gibt es.
    #expect(c.layout.bausteine.allSatisfy(c.layout.frei))
    #expect(c.tasten[0].values.filter { $0.art == .programm }.allSatisfy { FileManager.default.fileExists(atPath: $0.ziel!) })
    #expect(!c.layout.kacheln.contains { [.haWert, "claude"].contains($0.typ) || $0.typ.brauchtPult })
}

@Test func moduleSchalten() {
    var c = Config.standard
    #expect(c.moduleAus.isEmpty)
    c.schalten(.sq, false)
    c.schalten(.sq, false)
    #expect(c.ohneModule == ["sq"] && !c.tastenarten(schritt: true).contains(.sq))
    c.schalten(.sq, true)
    #expect(c.moduleAus.isEmpty)
    #expect(!c.seiten[0].values.contains { $0.art == .sq })
}

@MainActor @Test func haSequenz() {
    func s(_ id: String, _ befehl: String?) -> Taste { Taste(art: .ha, ziel: id, befehl: befehl) }
    let pause = Taste(art: .pause, ziel: "2")
    let ablauf = [s("switch.a", "on"), pause, s("light.c", nil), s("switch.b", "off"), s("switch.d", "on"),
                  Taste(art: .ha, ziel: "climate.e", grad: 20), Taste(art: .programm, ziel: "/x")]
    Plugins.anmelden(HomeAssistantErweiterung())
    #expect(Tastatur.rueckwaerts(ablauf) == [s("switch.d", "off"), s("light.c", nil), pause, s("switch.a", "off")])
    #expect(Sequenz.soll(ablauf.map(\.daten)) == ["switch.a": true, "switch.b": false, "switch.d": true])
    #expect(Temperatur.naechste(20, um: 1, min: 5, max: 30, raster: 0.5) == 21)
    #expect(Temperatur.naechste(30, um: 1, min: 5, max: 30, raster: 0.5) == 30)
}

/// Die Belegung übersteht den Weg durch die Schnittstelle, auch beim Wechsel der Art.
@Test func haTasteDurchDieSchnittstelle() {
    var t = Taste(art: .ha, titel: "Bad", ziel: "climate.bad", grad: 21.5, stufe: 0.5)
    let daten = t.daten
    t.daten = daten
    #expect(t == Taste(art: .ha, titel: "Bad", ziel: "climate.bad", grad: 21.5, stufe: 0.5))
    t.daten = TasteDaten(typ: "haGruppe", titel: "Gruppe", werte: ["ziele": "light.a\nlight.b"])
    #expect(t.art == .haGruppe && t.ziele == ["light.a", "light.b"] && t.ziel == nil && t.werte == nil && t.grad == nil)
}
