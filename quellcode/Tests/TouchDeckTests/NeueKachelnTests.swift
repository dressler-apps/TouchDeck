import Foundation
import Testing
@testable import ClaudePlugin
@testable import SynologyPlugin
@testable import DevonthinkPlugin
@testable import SQPlugin
@testable import TouchDeck
@testable import ZeitPlugin
@testable import MacPlugin
@testable import HomeAssistantPlugin
@testable import SpotifyPlugin
@testable import WetterPlugin
@testable import TimeMachinePlugin
@testable import AbfahrtenPlugin

@Test func countdownUndTimer() throws {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = .current
    let heute = try #require(Countdown.datum("2027-01-01"))
    let geburtstag = try #require(Countdown.datum("1990-03-01"))
    let naechster = Countdown.naechstes(geburtstag, jaehrlich: true, heute: heute, kalender: k)
    #expect(Countdown.text(naechster) == "2027-03-01")
    #expect(Countdown.tage(naechster, heute: heute, kalender: k) == 59)
    #expect(Countdown.naechstes(geburtstag, jaehrlich: false, heute: heute, kalender: k) == geburtstag)
    #expect(Countdown.naechstes(heute, jaehrlich: true, heute: heute + 3600, kalender: k) == heute)
    #expect(Zeitnehmer.text(299.2) == "5:00")
    #expect(Zeitnehmer.text(3725) == "1:02:05")
    #expect(Zeitnehmer.minuten(pause: true, runden: 4) == 15)
    #expect(Zeitnehmer.minuten(pause: true, runden: 1) == 5)
}

@Test func zwischenablageOhneVertrauliches() {
    var liste = Zwischenablage.aufnehmen("a", typen: [], in: [])
    liste = Zwischenablage.aufnehmen("b", typen: [], in: liste)
    liste = Zwischenablage.aufnehmen("a", typen: [], in: liste)
    #expect(liste.map(\.text) == ["a", "b"])
    #expect(Zwischenablage.aufnehmen("geheim", typen: ["org.nspasteboard.ConcealedType"], in: liste) == liste)
    #expect(Zwischenablage.aufnehmen("  \n", typen: [], in: liste) == liste)
}

@Test func verbraucherFassenHilfsprozesseZusammen() {
    let v = Verbraucher.lesen("""
      10     1   2.0   1000 /Applications/Safari.app/Contents/MacOS/Safari
      11    10   3.5   2000 /Applications/Safari.app/Contents/XPCServices/x.xpc/Contents/MacOS/Web Inhalt
      12     1   1.0    500 /usr/libexec/dienst
      20     1   0.0      0 /Applications/Sicherer.app/Contents/MacOS/Sicherer
      21    20   0.0      0 /usr/bin/osascript
      22    21   0.5    100 /usr/bin/ditto
    """).sorted { $0.cpu > $1.cpu }
    #expect(v.map(\.name).prefix(3) == ["Safari", "dienst", "ditto (Sicherer)"])
    #expect(v[0].cpu == 5.5 && v[0].ram == 3000 * 1024)
}

@Test func timeMachineZieleUndFortschritt() {
    let alt = Date(timeIntervalSince1970: 1000), neu = Date(timeIntervalSince1970: 2000)
    let plist: [String: Any] = ["Destinations": [["DestinationID": "A", "SnapshotDates": [neu, alt]],
                                                 ["DestinationID": "B", "LastKnownVolumeName": "TM"]]]
    let ziele = TimeMachineStand.ziele(["Destinations": [["ID": "A", "Name": "NAS"], ["ID": "B"]]], plist)
    #expect(ziele == [.init(id: "A", name: "NAS", letzte: neu), .init(id: "B", name: "TM", letzte: nil)])
    #expect(TimeMachineStand.ziele(nil, plist).map(\.name) == ["Netzlaufwerk", "TM"])
    let lauf = TimeMachineStand.lauf(#"DestinationID = "AB-12"; Progress = { Percent = "0.25"; _raw_Percent = "0.3"; }; Running = 1;"#)
    #expect(lauf.laeuft && lauf.anteil == 0.25 && lauf.ziel == "AB-12")
    #expect(TimeMachineStand.lauf(#"Percent = "-1"; Running = 0;"#).anteil == nil)
}

@Test func radarUndLuft() throws {
    let jetzt = try #require(ISO8601DateFormatter().date(from: "2027-01-01T08:00:00Z"))
    let antwort: [String: Any] = ["radar": [
        ["timestamp": "2027-01-01T07:00:00+00:00", "precipitation_5": [[NSNumber(value: 9)]]],
        ["timestamp": "2027-01-01T08:00:00+00:00", "precipitation_5": [[NSNumber(value: 0)]]],
        ["timestamp": "2027-01-01T08:05:00+00:00", "precipitation_5": [[NSNumber(value: 50)]]],
    ]]
    let werte = try #require(Regenwert.lesen(antwort, jetzt: jetzt))
    #expect(werte.map(\.staerke) == [0, 6])
    #expect(Regenwert.satz(werte).hasPrefix("Regen ab"))
    let luft = try #require(Luft.lesen(["current": ["european_aqi": NSNumber(value: 22), "grass_pollen": NSNumber(value: 60),
                                                    "birch_pollen": NSNumber(value: 0)]]))
    #expect(luft.index == 22 && luft.mitPollen)
    #expect(luft.pollen == [Luft.Pollen(name: "Gräser", menge: 60)])
    #expect(Luft.pollenstufe(60) == "hoch")
}

@Test func backupStatus() throws {
    let s = try #require(Sicherungsstatus.lesen(Data(#"{"zustand":"ok","letzterErfolg":"2027-01-01T09:00:00+01:00","gueltigTage":8}"#.utf8)))
    let erfolg = try #require(s.letzterErfolg)
    #expect(s.lage(erfolg + 86400) == .gut)
    #expect(s.lage(erfolg + 9 * 86400) == .ueberfaellig)
    var l = s
    (l.zustand, l.beginn) = ("laeuft", erfolg)
    #expect(l.lage(erfolg + 3600) == .laeuft && l.lage(erfolg + 13 * 3600) == .abgebrochen)
    #expect(Sicherungsstatus.lesen(Data("{}".utf8)) == nil)
}

@Test func abfahrtenLesen() throws {
    let a = try #require(Abfahrt.lesen(["stopTimes": [[
        "displayName": "U5", "headsign": "Ziel", "routeColor": "7e5330",
        "place": ["departure": "2027-01-01T08:57:00Z", "scheduledDeparture": "2027-01-01T08:55:00Z"],
    ]]]))
    #expect(a.count == 1 && a[0].linie == "U5" && a[0].zeit.timeIntervalSince(a[0].plan) == 120)
    #expect(Abfahrt.haltestellen([["type": "STOP", "id": "x", "name": "Markt", "country": "DE"], ["type": "ADDRESS"]]).map(\.id) == ["x"])
}

@Test func spotifyAnmeldungUndListen() {
    // Sollwert mit Python (hashlib, base64) berechnet.
    #expect(SpotifyWeb.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1r_wW1gFWFOEjXk") == "Ky8332pnMcxOtU8BbGwGcPXBrakkfCNuM6OSn-iKuBY")
    let a = SpotifyWeb.antwort("GET /callback?code=abc&state=z HTTP/1.1\r\nHost: x")
    #expect(a?.code == "abc" && a?.zustand == "z")
    #expect(SpotifyWeb.antwort("GET /favicon.ico HTTP/1.1") == nil)
    let liste = SpotifyWeb.eintraege([["album": ["uri": "spotify:album:1", "name": "A", "artists": [["name": "K"]]]],
                                      NSNull(), ["item": ["uri": "spotify:track:2", "name": "T"]]])
    #expect(liste.map(\.art) == ["album", "track"] && liste[0].unter == "K")
}

@Test func backupAlarmNachTagen() {
    let jetzt = Date(timeIntervalSince1970: 100 * 86400)
    var s = Sicherungsstatus(zustand: "ok", letzterErfolg: jetzt.addingTimeInterval(-15 * 86400))
    #expect(s.alarm(jetzt, nach: 14))
    #expect(!s.alarm(jetzt, nach: 21))
    #expect(!s.alarm(jetzt, nach: 0))
    s.zustand = "laeuft"
    #expect(!s.alarm(jetzt, nach: 14))
    #expect(!Sicherungsstatus(zustand: "fehler").alarm(jetzt, nach: 14))
}

@Test func timeMachineAlarmJeZiel() {
    let jetzt = Date(timeIntervalSince1970: 100 * 86400)
    var s = TimeMachineStand(ziele: [.init(id: "A", name: "NAS", letzte: jetzt),
                                     .init(id: "B", name: "TM", letzte: jetzt.addingTimeInterval(-20 * 86400)),
                                     .init(id: "C", name: "neu", letzte: nil)])
    #expect(s.alarm(jetzt, nach: 14))
    #expect(!s.alarm(jetzt, nach: 30))
    #expect(!s.alarm(jetzt, nach: 0))
    s.laeuft = true
    #expect(!s.alarm(jetzt, nach: 14))
}

@Test func verbindungenZumZielort() {
    let fahrt = { (linie: String, ab: String) -> [String: Any] in ["mode": "BUS", "displayName": linie, "from": ["departure": ab]] }
    let antwort: [String: Any] = ["itineraries": [
        ["endTime": "2027-01-01T11:10:00Z", "transfers": 1,
         "legs": [["mode": "WALK"], fahrt("S7", "2027-01-01T10:30:00Z"), fahrt("RE1", "2027-01-01T10:50:00Z")]],
        ["endTime": "2027-01-01T10:20:00Z", "legs": [["mode": "WALK"]]],
    ]]
    let v = Abfahrt.verbindungen(antwort)
    #expect(v?.count == 1)
    #expect(v?.first?.linie == "S7" && v?.first?.weiter == ["RE1"] && v?.first?.umstiege == 1)
    let orte: [[String: Any]] = [["type": "ADDRESS", "name": "Weg 1", "lat": 52.5, "lon": 13.4]]
    #expect(Abfahrt.haltestellen(orte, orte: true).first?.id == "52.5,13.4")
    #expect(Abfahrt.haltestellen(orte).isEmpty)
}

@Test func backupFortschritt() {
    let s = Sicherungsstatus.lesen(Data(#"{"zustand":"laeuft","fortschritt":0.42}"#.utf8))
    #expect(s?.fortschritt == 0.42)
    #expect(Sicherungsstatus.lesen(Data(#"{"zustand":"ok"}"#.utf8))?.fortschritt == nil)
}

@Test func spotifyZuletztGehoert() {
    let album = { (n: String) -> [String: Any] in ["uri": "spotify:album:\(n)", "name": n] }
    func posten(_ n: String, _ titel: Int, _ minute: Int, kontext: Bool = false) -> [String: Any] {
        var p: [String: Any] = ["played_at": "2027-01-02T10:\(String(format: "%02d", minute)):00.000Z",
                                "track": ["uri": "spotify:track:\(n)\(titel)", "album": album(n),
                                          "artists": [["uri": "spotify:artist:\(n)", "name": n]]]]
        if kontext { p["context"] = ["type": "album", "uri": "spotify:album:\(n)"] }
        return p
    }
    // „b“ lief als Album, „a“ mit drei Titeln, „einzeln“ nur mit einem.
    let antwort: [String: Any] = ["items": [posten("einzeln", 1, 50), posten("b", 1, 40, kontext: true),
                                            posten("a", 1, 30), posten("a", 2, 20), posten("a", 3, 10)]]
    let v = SpotifyWeb.Verlauf.lesen(antwort)
    #expect(v.alben.map(\.name) == ["b", "a"])
    #expect(v.kuenstler.map(\.name) == ["einzeln", "b", "a"])
    // Gerade erst Gehörtes bleibt vorn, auch wenn die Antwort von Spotify älter ist.
    var eben = SpotifyWeb.Eintrag(uri: "spotify:album:neu", name: "neu")
    eben.zeit = Date(timeIntervalSince1970: 2_000_000_000).timeIntervalSince1970
    #expect(SpotifyWeb.Verlauf(alben: [eben]).dazu(v).alben.map(\.name) == ["neu", "b", "a"])
    let liste = ["x", "a", "b"].map { SpotifyWeb.Eintrag(uri: "spotify:album:\($0)", name: $0) }
    #expect(SpotifyWeb.sortiert(liste, nach: v.alben.map(\.uri)).map(\.name) == ["b", "a", "x"])
    // Frühere Einträge für „Zuletzt“ werden übergangen.
    #expect(SpotifyKachel.Reiter.gezeigt(["zuletzt", "alben", "-zuletzt"]) == [.alben])
    func e(_ n: String, _ bild: String? = nil) -> SpotifyWeb.Eintrag { .init(uri: "spotify:album:\(n)", name: n, unter: "", bild: bild) }
    let sortiert = SpotifyWeb.zuerst([e("neu"), e("b")], [e("a"), e("b", "bild")])
    #expect(sortiert.map(\.name) == ["neu", "b", "a"] && sortiert[1].bild == "bild")
    #expect(SpotifyKachel.Reiter.gezeigt([]).isEmpty)
}

@Test func spektrumFindetDenTon() {
    let rate = 48_000.0
    let proben = (0..<2048).map { Float(sin(2 * Double.pi * 1000 * Double($0) / rate)) }
    let b = Tonspektrum.auswerten(proben, rate: rate)
    // 1 kHz liegt in Band 15 von 28 (40 Hz bis 16 kHz).
    #expect(b.count == 28 && b.firstIndex(of: b.max()!) == 15)
    #expect(b[15] > 0.9 && b[2] < 0.3)
    #expect(Tonspektrum.auswerten([Float](repeating: 0, count: 2048), rate: rate).allSatisfy { $0 == 0 })
}

@Test func wiedergabeAufAnderemGeraet() {
    let jetzt = Date(timeIntervalSince1970: 1000)
    let antwort: [String: Any] = ["is_playing": true, "progress_ms": 65_000, "device": ["name": "Echo"],
                                  "item": ["name": "Titel", "duration_ms": 200_000, "artists": [["name": "Band"]],
                                           "album": ["name": "Platte", "release_date": "2019-05-03"]]]
    let w = Wiedergabe.lesen(antwort, jetzt: jetzt)
    #expect(w?.geraet == "Echo" && w?.jahr == "2019" && w?.interpret == "Band")
    #expect(w?.position(jetzt + 10) == 75 && w?.position(jetzt + 900) == 200)
    #expect(Wiedergabe.zeit(75) == "1:15")
    #expect(Wiedergabe.lesen([String: Any]()) == nil)
}

@Test func nachempfundenePegel() {
    let a = Wiedergabe.nachempfunden(titel: "Lied", stelle: 12)
    #expect(a.count == Tonspektrum.baender && a.allSatisfy { $0 > 0 && $0 <= 1 })
    // Gleiche Stelle, gleiches Bild; so steht es beim Pausieren.
    #expect(a == Wiedergabe.nachempfunden(titel: "Lied", stelle: 12))
    #expect(a != Wiedergabe.nachempfunden(titel: "Lied", stelle: 12.3))
}

@Test func mikrofonVerstaerkung() {
    #expect(Mithoeren.verstaerkung(spitze: 0.07) > 9 && Mithoeren.verstaerkung(spitze: 0.07) < 11)
    // Stille wird nicht beliebig hochgezogen, Lautes nicht abgeschwächt.
    #expect(Mithoeren.verstaerkung(spitze: 0) == 30 && Mithoeren.verstaerkung(spitze: 1) == 1)
}

@Test func spotifyFensterNurAusblendenWennNeu() {
    #expect(Spotify.ausblenden(warVorn: false, warSichtbar: false, istVorn: false, istSichtbar: true))
    #expect(Spotify.ausblenden(warVorn: false, warSichtbar: true, istVorn: true, istSichtbar: true))
    // Lag es schon offen im Hintergrund oder vorn, bleibt es.
    #expect(!Spotify.ausblenden(warVorn: false, warSichtbar: true, istVorn: false, istSichtbar: true))
    #expect(!Spotify.ausblenden(warVorn: true, warSichtbar: true, istVorn: true, istSichtbar: true))
}

@Test func spektrumGleichtHoehenAus() {
    // Gleich laute Töne: oben darf nicht niedriger stehen als unten.
    func hoechster(_ f: Double) -> Float {
        let proben = (0..<2048).map { Float(sin(2 * .pi * f * Double($0) / 48_000)) * 0.05 }
        return Tonspektrum.auswerten(proben, rate: 48_000).max() ?? 0
    }
    #expect(hoechster(8000) > hoechster(100) + 0.2)
    #expect(Tonspektrum.ausgleich(800) == 0 && Tonspektrum.ausgleich(16_000) > 17)
}

@Test func sicherungJeDatenbank() throws {
    let json = """
    {"zustand":"laeuft","fortschritt":0.4,"datenbanken":[
      {"name":"A","anteil":0.25,"schritt":"fertig"},{"name":"B","anteil":0.5,"schritt":"export"},{"name":"C","anteil":0.25,"schritt":"wartet"}]}
    """
    let s = try #require(Sicherungsstatus.lesen(Data(json.utf8)))
    #expect(s.datenbanken.map(\.name) == ["A", "B", "C"])
    #expect(s.datenbanken.map { s.stufe($0, .laeuft) } == [.gesichert, .laeuft, .wartet])
    #expect(s.gesamt(.laeuft) == 0.4 && s.gesamt(.fehler) == 0.25)
    // Nach einem Abbruch ist das Unfertige nicht gesichert.
    #expect(s.stufe(s.datenbanken[2], .fehler) == .offen)
    #expect(Sicherungsstatus.schrittName("export", .offen) == "nicht gesichert")
}

@Test func synologyStand() {
    #expect(SynoAdresse.basis("nas.local")?.absoluteString == "https://nas.local:5001")
    #expect(SynoAdresse.basis("http://192.168.1.10/")?.absoluteString == "http://192.168.1.10:5000")
    #expect(SynoAdresse.basis(" ") == nil)
    #expect(SynoAdresse.basis("https://x.de9.quickconnect.to/")?.absoluteString == "https://x.de9.quickconnect.to")
    let gut = SynoStand.Aufgabe.lesen(["name": "Foto"], ["last_bkp_result": "done", "last_bkp_time": "2027/01/01 02:00", "status": "none"])
    #expect(gut.lage == .gut && gut.letzterErfolg != nil)
    #expect(gut.ueberfaellig(gut.letzterErfolg! + 15 * 86400, nach: 14) && !gut.ueberfaellig(gut.letzterErfolg! + 86400, nach: 14))
    let laeuft = SynoStand.Aufgabe.lesen(["name": "Foto"], ["last_bkp_result": "backingup", "progress": ["progress": 40]])
    #expect(laeuft.lage == .laeuft && laeuft.fortschritt == 0.4)
    #expect(SynoStand.Aufgabe.lesen([:], ["last_bkp_result": "failed"]).lage == .fehler)
    let v = SynoStand.Volume.lesen(["id": "volume_1", "status": "normal", "size": ["total": "4000", "used": "1000"]])
    #expect(v?.name == "Volume 1" && v?.anteil == 0.25)
}

/// Die Reihenfolge folgt dem angezeigten Namen, nicht der Kennung.
@Test func pluginsStehenAlphabetisch() {
    let namen = ["a": "Zwischenablage", "b": "Übersicht", "c": "akkustand", "d": "Timer", "e": "Wetter", "g": "Timer"]
    #expect(Modul.sortiert(namen).map(\.rawValue) == ["c", "d", "g", "b", "e", "a"])
    #expect(Modul.sortiert([:]).isEmpty)
}

@MainActor @Test func neuFolgtDenModulen() {
    anmelden()
    pultAnmelden()
    #expect(Kachel.Typ("synology").gruppe == .modul(Modul(rawValue: "synology")) && Kachel.Typ.sqBank.gruppe == .modul(Modul(rawValue: "sq")))
    #expect(Kachel.Typ.timemachine.gruppe == .mac && Kachel.Typ.wetter.gruppe == .draussen)
    #expect(Kachelgruppe.alle.count == Kachelgruppe.allgemein.count + Modul.allCases.count)
}

@MainActor
@Test func antippenOeffnetPassendes() throws {
    anmelden()
    #expect(Oeffnen.ziel(Kachel(typ: "claude")) == "app:com.anthropic.claudefordesktop")
    #expect(HomeAssistantErweiterung.seite("ha.local:8123") == "http://ha.local:8123")
    #expect(HomeAssistantErweiterung.seite("") == nil && Oeffnen.ziel(Kachel(typ: .tasten)) == nil)
    var k = Kachel(typ: .wetter)
    k.oeffnet = ""
    #expect(Oeffnen.ziel(k) == nil)
    k.oeffnet = "https://example.org"
    let gelesen = try JSONDecoder().decode(Kachel.self, from: JSONEncoder().encode(k))
    #expect(Oeffnen.ziel(gelesen) == "https://example.org" && Oeffnen.name("https://example.org/a") == "example.org")
}

@Test func timeMachineFehler() {
    let jetzt = Date()
    let plist: [String: Any] = ["Destinations": [
        ["DestinationID": "A", "RESULT": 0, "AttemptDates": [jetzt - 7200]],
        ["DestinationID": "B", "RESULT": 37, "AttemptDates": [jetzt - 60]]]]
    var stand = TimeMachineStand(ziele: TimeMachineStand.ziele(nil, plist))
    #expect(stand.ziele.map(\.fehler) == [nil, "Quell-Laufwerk wurde während der Sicherung getrennt"])
    #expect(stand.zuletztGescheitert)
    #expect(stand.ziele.map { $0.schlecht(jetzt, nach: 14) } == [false, true])
    var alt = stand.ziele[0]
    alt.letzte = jetzt - 15 * 86400
    #expect(alt.schlecht(jetzt, nach: 14) && !alt.schlecht(jetzt, nach: 0))
    stand.laeuft = true
    #expect(!stand.zuletztGescheitert)
}

@Test func wischenBlaettertEinmalJeGeste() {
    var z = Radwischen.Zaehler()
    #expect(z.schritt(-30, beginn: true, geste: true, zeit: 0) == nil)
    #expect(z.schritt(-40, beginn: false, geste: true, zeit: 0.02) == 1)
    #expect(z.schritt(-80, beginn: false, geste: true, zeit: 0.04) == nil)
    #expect(z.schritt(70, beginn: true, geste: true, zeit: 1) == -1)
    // Kipprad ohne Gesten: erneut erst nach einer Pause.
    #expect(z.schritt(-1, beginn: false, geste: false, zeit: 2) == 1)
    #expect(z.schritt(-1, beginn: false, geste: false, zeit: 2.1) == nil)
    #expect(z.schritt(-1, beginn: false, geste: false, zeit: 3) == 1)
}

@Test func mixUndLayerTasten() throws {
    var r = SQRegler()
    let tasten = r.ansichtTasten(belegt: [2])
    #expect(tasten.map(\.bezeichnung).prefix(6) == ["LR", "Aux 1", "Aux 2", "Aux 3", "Aux 4", "FX 1"])
    #expect(tasten.filter { $0.art == .layer }.count == 6 && tasten.last == SQAnsichtTaste(art: .geraet, nummer: 2))
    r.ansichten = [SQAnsichtTaste(art: .layer, nummer: 1, titel: "Band")]
    let gelesen = try JSONDecoder().decode(SQRegler.self, from: JSONEncoder().encode(r))
    #expect(gelesen.ansichtTasten(belegt: [0]) == r.ansichten)
}

@MainActor @Test func sendsOnFader() {
    #expect(SQAnsicht.mix(SQKanal(art: .aux, nummer: 3)) == 3 && SQAnsicht.mix(SQKanal(art: .fxsend, nummer: 2)) == 14)
    #expect(SQAnsicht.mix(SQKanal(art: .lr, nummer: 1)) == 0 && SQAnsicht.mix(SQKanal(art: .input, nummer: 1)) == nil)
    let a = SQAnsicht()
    a.umschalten(3)
    #expect(a.ziel == 3)
    a.umschalten(3)
    #expect(a.ziel == 0)
    #expect(SQTaste(funktion: .sends, nr: 99).passend.nr == 16 && SQTaste(funktion: .sends, nr: 3).kurz == "Mix Aux 3")
}

/// Im Test sind die Plugins eingebunden statt geladen.
@MainActor private func anmelden() {
    Plugins.anmelden(ClaudeErweiterung())
    Plugins.anmelden(SynologyErweiterung())
}

/// Die Adresse früherer Versionen wandert zum Plugin.
@Test func haAdresseZiehtUm() throws {
    var alt = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.standard)) as? [String: Any])
    alt["haAdresse"] = "ha.local:8123"
    let c = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: alt))
    #expect(c.pluginWerte["homeAssistant"]?["adresse"] == "ha.local:8123")
}

@Test func spotifyLautstaerkeDesGeraets() {
    func lauf(_ geraet: [String: Any]) -> Wiedergabe? {
        Wiedergabe.lesen(["item": ["name": "T"], "device": geraet] as [String: Any], mac: "MeinMac")
    }
    let alexa = lauf(["name": "Küche", "type": "Speaker", "volume_percent": 40, "supports_volume": true])
    #expect(alexa?.fern == true && alexa?.lautstaerke == 40)
    #expect(lauf(["name": "MeinMac", "type": "Computer", "volume_percent": 70])?.fern == false)
    #expect(lauf(["name": "TV", "type": "TV", "volume_percent": 30, "supports_volume": false])?.lautstaerke == nil)
}

@Test func sammelPluginHatEinenSchalter() {
    var c = Config(layouts: [], aktivesLayout: "")
    c.ohneModule = ["ton", "zeit.a", "zeit.b", "wetter"]
    c.sammlungenAngleichen(["ton": "Mac", "akku": "Mac", "zeit.a": "Zeit", "zeit.b": "Zeit"])
    #expect(c.ohneModule == ["zeit.a", "zeit.b", "wetter"])
}

@Test func spotifyGeraete() {
    let antwort: [String: Any] = ["devices": [
        ["id": "2", "name": "EchoKueche", "type": "Speaker", "is_active": false],
        ["id": "1", "name": "Mac Studio", "type": "Computer", "is_active": false],
        ["id": "3", "name": "EchoBuero", "type": "Speaker", "is_active": true],
        ["id": "4", "name": "Gesperrt", "type": "Speaker", "is_restricted": true],
    ]]
    let liste = SpotifyWeb.Geraet.lesen(antwort)
    #expect(liste.map(\.name) == ["EchoBuero", "EchoKueche", "Mac Studio"])
    #expect(liste.first?.aktiv == true)
    #expect(SpotifyWeb.Geraet.lesen(nil).isEmpty)
}

@Test func spotifyReiterUndSortierung() {
    #expect(SpotifyKachel.Reiter.gezeigt(["suche", "alben", "suche"]) == [.suche, .alben])
    #expect(SpotifyKachel.Reiter.gezeigt(nil).first == .alben)
    let liste = [("b", "Zorro"), ("a10", "Abba"), ("a2", "Abba")].map { SpotifyWeb.Eintrag(uri: $0.0, name: $0.0, unter: $0.1) }
    func namen(_ sortierung: String) -> [String] {
        SpotifyStoebern(KachelDaten(werte: ["sortierung": sortierung])).ordnen(liste).map(\.name)
    }
    #expect(namen("name") == ["a2", "a10", "b"])
    #expect(namen("interpret") == ["a2", "a10", "b"])
    #expect(namen("gehoert") == ["b", "a10", "a2"])
}

@Test func spotifyWarteschlangeVerschieben() {
    let liste = ["a", "b", "c"].map { SpotifyWeb.Eintrag(uri: $0, name: $0) }
    let runter = SpotifyWeb.verschoben(liste, "a", um: 1)
    #expect(runter?.0.map(\.uri) == ["b", "a", "c"] && runter?.1 == 0 && runter?.2 == 2)
    let rauf = SpotifyWeb.verschoben(liste, "c", um: -1)
    #expect(rauf?.0.map(\.uri) == ["a", "c", "b"] && rauf?.1 == 2 && rauf?.2 == 1)
    #expect(SpotifyWeb.verschoben(liste, "a", um: -1) == nil && SpotifyWeb.verschoben(liste, "c", um: 1) == nil)
}
