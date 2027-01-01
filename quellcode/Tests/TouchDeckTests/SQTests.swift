import Foundation
import Network
import Testing
@testable import TouchDeck
@testable import SpotifyPlugin
@testable import AkkuPlugin
@testable import KalenderPlugin

@Test func sqRahmen() {
    #expect(SQKanal(art: .input, nummer: 16).muteRahmen(true) == [0xF7, 7, 7, 0x0C, 15, 0, 1, 0])
    #expect(SQKanal(art: .dca, nummer: 2).muteRahmen(false) == [0xF7, 7, 7, 0x1C, 1, 0, 0, 0])
    #expect(SQKanal(art: .input, nummer: 1, aux: 3).pegelRahmen(0x8000) == [0xF7, 7, 7, 0x0E, 0, 0x12, 0, 0x80])
    #expect(SQKanal(art: .lr, nummer: 1).pegelRahmen(0) == [0xF7, 7, 7, 0x0E, 104, 0x20, 0, 0])
    #expect(SQProtokoll.szene(257) == [[0xF7, 0, 2, 0x1B, 0, 1, 0xFF, 0xFF], [0xF7, 0, 2, 0x13, 0, 0x21, 0, 0]])
    #expect(SQProtokoll.softKey(3, gedrueckt: true) == [0xF7, 0x20, 0x20, 0x0D, 2, 0, 0, 1])
    #expect(SQProtokoll.usb(3, multitrack: true) == [0xF7, 0x19, 0x19, 0x11, 3, 0xFF, 0, 0])
    #expect(SQProtokoll.tempo(500) == [0xF7, 0x15, 0x15, 0x22, 0xF4, 0x01, 0, 0])
}

@Test func sqPegel() {
    #expect(SQPegel.wert(0) == 0x8000 && SQPegel.db(0x8000) == 0)
    #expect(SQPegel.wert(-90) == 0 && SQPegel.text(0) == "−∞")
    #expect(SQPegel.text(SQPegel.wert(3)) == "+3,0")
    #expect(SQPegel.schritt(0, um: -3) == 0)
    #expect(SQPegel.schritt(0, um: 3) == SQPegel.wert(-60))
    #expect(SQPegel.schritt(SQPegel.wert(9), um: 3) == SQPegel.wert(10))
}

/// Zustandsblock: Eingang 2 stumm und bei −6 dB auf dem Hauptfader, Name „Sänger“.
private func testblock() -> [UInt8] {
    var b = [UInt8](repeating: 0, count: SQProtokoll.blockLaenge)
    b[336 * 3 + 544] = 0b10
    let pegel = SQPegel.wert(-6), lage = 43520 + 300 + 6 * 16
    (b[lage], b[lage + 1]) = (UInt8(pegel & 0xFF), UInt8(pegel >> 8))
    for (i, z) in Array("Sänger".utf8).enumerated() { b[212 + 336 * 3 + i] = z }
    return b
}

@Test func sqBlockLesen() {
    let block = Data(testblock())
    let kanal = SQKanal(art: .input, nummer: 2)
    #expect(kanal.mute(in: block) == true && kanal.pegel(in: block) == SQPegel.wert(-6))
    #expect(kanal.name(in: block) == "Sänger")
    #expect(SQKanal(art: .input, nummer: 1).mute(in: block) == false)
}

@Test func sqAnmeldungUndSperre() {
    var p = SQProtokoll(udpPort: 0x1234)
    #expect(p.anmeldung == [0x7F, 0, 2, 0, 0, 0, 0x34, 0x12])
    #expect(p.empfangen(Data(SQProtokoll.rahmen(0))) == [.senden(SQProtokoll.rahmen(1))])
    // Unbekannte Firmware: danach wird nichts mehr gesendet.
    let antwort = p.empfangen(Data(SQProtokoll.rahmen(2, [1, 1, 7, 0, 0, 0])))
    #expect(antwort == [.firmware("1.7.0", geprueft: false, usb: false)])
}

/// Nachgebildetes Pult: Anmeldung, Zustandsblock, und es merkt sich die empfangenen Bytes.
@MainActor private final class Testpult {
    let horcher: NWListener
    var empfangen: [UInt8] = []
    private var leitung: NWConnection?

    init() throws {
        horcher = try NWListener(using: .tcp, on: .any)
        horcher.newConnectionHandler = { [weak self] c in
            MainActor.assumeIsolated {
                self?.leitung = c
                c.start(queue: .main)
                self?.lesen(c)
            }
        }
        horcher.start(queue: .main)
    }

    private func lesen(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] daten, _, ende, _ in
            MainActor.assumeIsolated {
                guard let self, let daten else { return }
                let neu = Array(daten)
                self.empfangen += neu
                var antwort: [UInt8] = []
                if neu.starts(with: [0x7F, 0x00]) { antwort = SQProtokoll.rahmen(0x00) }
                if neu.starts(with: [0x7F, 0x01]) { antwort = SQProtokoll.rahmen(0x02, [1, 1, 6, 3, 0, 0]) }
                if neu.starts(with: [0x7F, 0x14]) { antwort = SQProtokoll.rahmen(0x15) }
                if neu.starts(with: [0x7F, 0x0B]) { antwort = SQProtokoll.rahmen(0x0C) + SQProtokoll.rahmen(0x04, testblock()) }
                if !antwort.isEmpty { c.send(content: Data(antwort), completion: .contentProcessed { _ in }) }
                if !ende { self.lesen(c) }
            }
        }
    }
}

@MainActor @Test func sqVerbindungMitNachgebildetemPult() async throws {
    let pult = try Testpult()
    for _ in 0..<50 where pult.horcher.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(50)) }
    let sq = SQ(port: try #require(pult.horcher.port))
    sq.verbinden("127.0.0.1")
    for _ in 0..<60 where !sq.verbunden { try await Task.sleep(for: .milliseconds(50)) }
    let kanal = SQKanal(art: .input, nummer: 2)
    #expect(sq.verbunden && sq.mute(kanal) == true && sq.name(.input, 2) == "Sänger")
    #expect(sq.muteUmschalten(kanal) && sq.mute(kanal) == false)
    #expect(sq.pegelSchritt(kanal, um: 3) && sq.pegel(kanal) == SQPegel.wert(-3))
    try await Task.sleep(for: .milliseconds(300))
    func angekommen(_ f: [UInt8]) -> Bool { pult.empfangen.indices.contains { pult.empfangen[$0...].starts(with: f) } }
    #expect(angekommen(kanal.muteRahmen(false)))
    #expect(angekommen(kanal.pegelRahmen(SQPegel.wert(-3))))
    sq.trennen()
    pult.horcher.cancel()
}

@MainActor @Test func sqMeterpaket() {
    #expect(SQMeter.lage(SQKanal(art: .input, nummer: 2), gruppen: 0, aux: 12)?.stellen == [3])
    #expect(SQMeter.lage(SQKanal(art: .aux, nummer: 2), gruppen: 4, aux: 8)?.stellen == [96, 105])
    #expect(SQMeter.lage(SQKanal(art: .dca, nummer: 1), gruppen: 0, aux: 12) == nil)
    var paket: [UInt8] = [0x7F, 0x16, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 2 * 144)
    (paket[12], paket[13]) = (0, 0x86) // Eingang 2: +6 dB
    let sq = SQ()
    sq.meterUebernehmen(Data(paket))
    #expect(sq.meter(SQKanal(art: .input, nummer: 2)) == 6)
    #expect(sq.meter(SQKanal(art: .input, nummer: 1)) == -.infinity)
}

@Test func sqKlangRahmenUndLage() {
    var b = [UInt8](testblock())
    let s = 336 * 3 // Eingang 2
    (b[s + 236], b[s + 238]) = (5, 1)          // lokale Buchse 6
    (b[80028 + 20], b[80028 + 21]) = (0, 0x9E)  // +30 dB
    (b[s + 342], b[s + 343]) = (0, 0x86)        // LM-Gain +6 dB
    let block = Data(b), kanal = SQKanal(art: .input, nummer: 2)
    #expect(SQParam.gain.lesen(kanal, in: block).map(SQKlang.db) == 30)
    #expect(SQParam.gain.rahmen(kanal, SQKlang.roh(db: 31), in: block) == [0xF7, 0x0C, 0x0C, 0x0C, 5, 1, 0, 0x9F])
    #expect(SQParam.gain.lesen(SQKanal(art: .input, nummer: 1), in: block) == nil) // keine lokale Buchse
    #expect(SQParam.eqGain(1).lesen(kanal, in: block).map(SQKlang.db) == 6)
    #expect(SQParam.eqGain(1).rahmen(kanal, 0x8000, in: block) == [0xF7, 0x11, 0x11, 0x10, 1, 0, 0, 0x80])
    #expect(SQParam.pan(aux: 0).rahmen(kanal, 37, in: block) == [0xF7, 7, 7, 0x10, 1, 0x20, 37, 0])
    #expect(SQParam.eqForm(1).rahmen(kanal, 0, in: block) == nil)
    // Ausgänge haben den PEQ, aber keinen eigenen Hochpass; DCA hat keines von beiden.
    #expect(SQParam.eqGain(0).rahmen(SQKanal(art: .lr, nummer: 1), 0x8000, in: block) == [0xF7, 0x11, 0x11, 0x0C, 104, 0, 0, 0x80])
    #expect(SQParam.hpfAn.rahmen(SQKanal(art: .lr, nummer: 1), 1, in: block) == nil)
    #expect(SQParam.eqGain(0).rahmen(SQKanal(art: .dca, nummer: 1), 0x8000, in: block) == nil)
}

@Test func sqKurve() {
    #expect(abs(SQKlang.hz(SQKlang.roh(hz: 1000)) - 1000) < 0.5)
    let glocke = SQKlang.Band(gain: 6, hz: 1000, q: 1, form: 0)
    #expect(abs(SQKlang.gang(glocke, bei: 1000) - 6) < 0.01 && abs(SQKlang.gang(glocke, bei: 20)) < 0.1)
    #expect(abs(SQKlang.gang(.init(gain: 6, hz: 200, q: 0.7, form: 6), bei: 20) - 6) < 0.3)
    #expect(SQKlang.gang(.init(gain: 0, hz: 200, q: 0.7, form: 11), bei: 20) < -30)
}

@Test func bausteineTauschen() throws {
    let zug = { (x: Int) in Baustein(x: x, y: 7, w: 5, h: 13, kachel: Kachel(typ: .sqFader, sq: SQRegler())) }
    var layout = Layout(name: "T", bausteine: [Baustein(x: 0, y: 0, w: 14, h: 7, kachel: Kachel(typ: .sqBridge)), zug(0), zug(5)])
    var zweiter = layout.bausteine[2]
    zweiter.x = 0
    layout = try #require(layout.mit(zweiter))
    #expect(layout.bausteine[2].x == 0 && layout.bausteine[1].x == 5)
    zweiter.y = 0 // passt nicht in die Meterbridge
    #expect(layout.mit(zweiter) == nil)

    let mischen = Raster.mischen()
    #expect(mischen.bausteine.last?.kachel.typ == .tasten && mischen.bausteine.dropLast().last?.kachel.sq?.bereiche == [SQBereich(von: 1, bis: 16)])
    for b in mischen.bausteine { #expect(mischen.frei(b)) }
}

@Test func sqLayerUndFXWege() {
    var b = [UInt8](testblock())
    let f = 105 + 97 * 5
    b.replaceSubrange(f..<f + 12, with: [1, 0, 0, 1, 64, 0, 2, 3, 0, 1, 115, 0])
    #expect(SQLayer.kanaele(5, in: Data(b)) == [SQKanal(art: .input, nummer: 1), SQKanal(art: .fxreturn, nummer: 1),
                                              SQKanal(art: .dca, nummer: 4), SQKanal(art: .matrix, nummer: 1)])
    let fx2 = SQKanal(art: .input, nummer: 1, aux: 14)
    #expect(fx2.gueltig && fx2.pegelRahmen(0x8000) == [0xF7, 7, 7, 0x0E, 0, 0x24, 0, 0x80])
    #expect(SQKanal.aux(ziel: 0x24) == 14 && SQKanal.aux(ziel: 0x11) == 2 && SQKanal.aux(ziel: 0x20) == 0)
}

@MainActor @Test func sqPlaetzeZuweisen() throws {
    let store = ConfigStore(datei: URL(fileURLWithPath: NSTemporaryDirectory() + "td-\(UUID())/config.json"))
    store.aendern { $0 = .standard }
    let editor = LayoutEditor(store: store)
    editor.waehlen("layout-2")
    let bank = try #require(editor.layout.bausteine.last { $0.kachel.typ == .sqBank })
    let sq = SQ()
    func plaetze() -> [SQKanal?] { editor.inhalt(editor.layout.bausteine.first { $0.id == bank.id }!.kachel.sq!, sq) }
    #expect(editor.ablegen("kanal:aux:3", auf: 0, bank: bank.id, sq: sq))
    #expect(plaetze().count == 16 && plaetze()[0] == SQKanal(art: .aux, nummer: 3) && plaetze()[1] == SQKanal(art: .input, nummer: 2))
    #expect(editor.ablegen("platz:0", auf: 2, bank: bank.id, sq: sq))
    #expect(plaetze()[2] == SQKanal(art: .aux, nummer: 3) && plaetze()[0] == SQKanal(art: .input, nummer: 2))
    #expect(!editor.ablegen("Unsinn", auf: 0, bank: bank.id, sq: sq))
    // Sichern und wieder laden behält die Plätze.
    let geladen = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(store.config))
    #expect(geladen == store.config)
}

@Test func sqGestenVorgaben() throws {
    let anzeige = SQTaste(funktion: .pegel)
    #expect(anzeige.tippenGeste == .mute && anzeige.doppeltGeste == .nullDB && anzeige.haltenGeste == .regler)
    let mute = SQTaste(funktion: .mute)
    #expect(mute.tippenGeste == .funktion && mute.doppeltGeste == .nichts && mute.haltenGeste == .regler)
    #expect(!SQTaste(funktion: .szene).brauchtGesten)
    #expect(SQTaste(funktion: .mute, art: .mutegroup).haltenGeste == .nichts)
    // Alte Tasten ohne Angaben bleiben lesbar.
    var alt = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(mute)) as? [String: Any])
    alt["halten"] = nil
    #expect(try JSONDecoder().decode(SQTaste.self, from: JSONSerialization.data(withJSONObject: alt)) == mute)
}

@Test func vorlagenUndPlatz() throws {
    var layout = Config.standard.layouts[0]
    let voll = try #require(layout.mitPlatz(fuer: Kachel(typ: .sqKachel), w: 4, h: 5))
    for b in voll.layout.bausteine { #expect(voll.layout.frei(b)) }
    #expect(voll.layout.bausteine.count == layout.bausteine.count + 1)
    var vorlage = Raster.mischen()
    vorlage.name = "SQ"
    layout.uebernehmen(vorlage)
    #expect(layout.bausteine.count == 4 && layout.bausteine[0].id != vorlage.bausteine[0].id)
}

@MainActor @Test func sqTippenHaltenZiehen() async throws {
    let pult = try Testpult()
    for _ in 0..<50 where pult.horcher.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(50)) }
    let sq = SQ(port: try #require(pult.horcher.port))
    sq.verbinden("127.0.0.1")
    for _ in 0..<60 where !sq.verbunden { try await Task.sleep(for: .milliseconds(50)) }
    let k = SQKanal(art: .input, nummer: 2), fenster = SQReglerFenster(), bedienung = SQBedienung()
    let taste = SQTaste(funktion: .pegel, nummer: 2)
    func druecken(_ dauer: Int, ziehen: CGFloat = 0) async throws {
        bedienung.beginnen(taste, sq: sq, fenster: fenster) {}
        try await Task.sleep(for: .milliseconds(dauer))
        if ziehen != 0 { bedienung.bewegt(CGSize(width: 0, height: ziehen), einheit: 6) }
        bedienung.loslassen()
    }
    let mute: Bool? = sq.mute(k), stand: Int? = sq.pegel(k)
    let stumm = try #require(mute), pegel = try #require(stand)
    // Antippen: Mute, aber erst nach der Doppeltipp-Frist.
    try await druecken(20)
    #expect(sq.mute(k) == stumm)
    try await Task.sleep(for: .milliseconds(500))
    #expect(sq.mute(k) == !stumm && sq.pegel(k) == pegel)
    // Halten und ziehen: Regler auf, Pegel steigt, beim Loslassen zu.
    try await druecken(500, ziehen: -60)
    #expect(fenster.kanal == nil)
    #expect(SQPegel.db(sq.pegel(k) ?? 0) > SQPegel.db(pegel))
    #expect(sq.mute(k) == !stumm)
    // Doppeltipp: 0 dB, ohne Mute.
    try await druecken(20)
    try await druecken(20)
    try await Task.sleep(for: .milliseconds(500))
    #expect(sq.pegel(k) == SQPegel.wert(0) && sq.mute(k) == !stumm)
    // Weggezogen, bevor gehalten war: nichts.
    try await druecken(20, ziehen: -60)
    try await Task.sleep(for: .milliseconds(500))
    #expect(sq.pegel(k) == SQPegel.wert(0) && sq.mute(k) == !stumm)
    sq.trennen()
    pult.horcher.cancel()
}

@MainActor @Test func tasteUnterDemZeiger() {
    let g = CGSize(width: 600, height: 600)
    let mass = Tastenmass(g, spalten: 5, zeilen: 5)
    #expect(mass.platz(bei: CGPoint(x: 20, y: 20)) == 0)
    #expect(mass.platz(bei: CGPoint(x: 590, y: 20)) == 4)
    #expect(mass.platz(bei: CGPoint(x: 300, y: 590)) == 22)
    #expect(mass.platz(bei: CGPoint(x: -5, y: 20)) == nil)
    // Bisherige Plätze bleiben, neue bekommen eigene Nummern.
    #expect(Tastenplan.platz(4, 4) == 24 && Tastenplan.platz(0, 5) == 1005 && Tastenplan.platz(5, 0) == 1500)
}

@Test func haVerlauf() {
    let jetzt = Date(), h = 3600.0
    let punkte = HAVerlauf.lesen([["s": "10", "lu": jetzt.timeIntervalSince1970 - 12 * h],
                                  ["s": "unavailable", "lu": jetzt.timeIntervalSince1970 - 6 * h],
                                  ["s": "30", "lu": jetzt.timeIntervalSince1970 - 3 * h]])
    // Vor dem ersten Punkt und während des Ausfalls bleibt es leer.
    #expect(HAVerlauf.zahlen(punkte, bis: jetzt, anzahl: 8) == [nil, nil, nil, nil, 10, 10, nil, 30])
    let tuer = [HAPunkt(zeit: jetzt - 24 * h, wert: "locked"), HAPunkt(zeit: jetzt - 5 * h, wert: "unlocked"),
                HAPunkt(zeit: jetzt - 5 * h + 60, wert: "locked")]
    #expect(HAVerlauf.zustaende(tuer, bis: jetzt, anzahl: 4) == [false, false, false, true])
    var alt = tuer
    HAVerlauf.anhaengen(HAPunkt(zeit: jetzt + 30 * h, wert: "locked"), an: &alt)
    #expect(alt.count == 2)
}

@Test func haSequenz() {
    func s(_ id: String, _ befehl: String?) -> Taste { Taste(art: .ha, ziel: id, befehl: befehl) }
    let pause = Taste(art: .pause, ziel: "15")
    let ablauf = [s("switch.a", "on"), pause, s("switch.b", "off"), s("light.c", nil), s("switch.d", "on")]
    #expect(Sequenz.rueckwaerts(ablauf) == [s("switch.d", "off"), s("light.c", nil), pause, s("switch.a", "off")])
    #expect(Sequenz.soll(ablauf) == ["switch.a": true, "switch.b": false, "switch.d": true])
    #expect(Temperatur.naechste(20, um: 1, min: 5, max: 30, raster: 0.5) == 21)
    #expect(Temperatur.naechste(30, um: 1, min: 5, max: 30, raster: 0.5) == 30)
}

@Test func monatsblattUndBesprechung() throws {
    let k = Monatsblatt.kalender
    let tag = try #require(k.date(from: DateComponents(year: 2026, month: 12, day: 24)))
    let wochen = Monatsblatt.wochen(tag)
    #expect(wochen.map(\.kw) == [49, 50, 51, 52, 53])
    #expect(wochen[0].tage[0] == nil && wochen[0].tage[1] != nil)
    let link = Kalender.besprechung([nil, "Teams <https://teams.microsoft.com/l/meetup-join/abc%40x?c=1> Ende"])
    #expect(link?.absoluteString == "https://teams.microsoft.com/l/meetup-join/abc%40x?c=1")
    #expect(Kalender.besprechung(["Raum 3", "https://example.com"]) == nil)
}

@Test func altesLayoutBekommtTastenfeld() throws {
    let alt = #"{"id":"a","name":"Alt","tasten":true,"bausteine":[]}"#
    let layout = try JSONDecoder().decode(Layout.self, from: Data(alt.utf8))
    #expect(layout.bausteine.map(\.kachel.typ) == [.tasten] && layout.spalten == 38)
    // Einmal gesichert, kommt kein zweites dazu und ein entferntes nicht wieder.
    var leer = layout
    leer.bausteine = []
    #expect(try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(leer)).bausteine.isEmpty)
}

/// Liest nur; an Lautstärke und Geräten wird nichts verstellt.
@MainActor @Test func tonUndAkkuLesen() {
    let ton = Ton()
    ton.auffrischen()
    #expect(ton.geraete.filter { $0.standard }.count <= 2)
    for a in Akkustand.lesen() { #expect((0...100).contains(a.prozent)) }
    let messwerte = Messwerte(store: ConfigStore(datei: URL(fileURLWithPath: NSTemporaryDirectory() + "td-\(UUID())/config.json")))
    messwerte.messen()
    for id in messwerte.werte.keys { #expect(Messwerte.namen[id] != nil, "\(id)") }
}

@MainActor @Test func lautstaerkeTasten() {
    let spotify = SpotifyErweiterung()
    func regelt(_ aktion: String) -> Bool { spotify.tasteRegler("spotify", TasteDaten(ziel: aktion)) != nil }
    #expect(regelt("stumm") && regelt("lauter") && !regelt("vor"))
    #expect(Taste.medien(.stumm).macLautstaerke && !Taste.medien(.playpause).macLautstaerke)
    #expect(!Taste(art: .spotify, ziel: "stumm").macLautstaerke)
}

@Test func stereoPaar() {
    #expect(SQ.paarName("MacL", "MacR") == "Mac L/R")
    #expect(SQ.paarName("Git 1", "Git 2") == "Git 1/2")
    #expect(SQ.paarName("Vox", "Bass") == "Vox + Bass")
    let t = SQTaste(funktion: .pegel, nummer: 1, zweiter: 2)
    #expect(t.kanaele.map(\.nummer) == [1, 2] && t.passend == t)
    #expect(SQTaste(funktion: .mute, nummer: 3, zweiter: 3).passend.zweiter == nil)
}

@Test func gateUndKompressor() {
    var b = [UInt8](testblock())
    let streifen = 336 * 2 // Eingang 1
    (b[streifen + 310], b[streifen + 311]) = (0x00, 0x62) // Threshold −30 dB
    b[streifen + 514] = 1
    let k = SQKanal(art: .input, nummer: 1), block = Data(b)
    #expect(SQParam.dyn(.gateThr).lesen(k, in: block) == 0x6200 && SQParam.dyn(.compAn).lesen(k, in: block) == 1)
    #expect(SQParam.dyn(.gateHold).rahmen(k, 0x1234, in: block) == [0xF7, 0x0F, 0x0F, 0x12, 0, 0, 0x34, 0x12])
    #expect(SQParam.dyn(.compAttack).rahmen(k, 0x1234, in: block) == [0xF7, 0x13, 0x13, 0x11, 0, 0, 0x34, 0x12])
    // Gate nur an Eingängen.
    #expect(SQParam.dyn(.gateThr).lesen(SQKanal(art: .aux, nummer: 1), in: block) == nil)
    #expect(abs(SQDyn.ms(SQDyn.roh(ms: 200)) - 200) < 0.1 && SQDyn.ratios.count == 41)
}

@Test func fxReglerNurFuerVermesseneEffekte() {
    for code in [2, 3, 4, 5, 8, 9, 13, 29, 35] {
        let liste = SQFX.regler(code)
        #expect(!liste.isEmpty && Set(liste.map(\.name)).count == liste.count && liste.allSatisfy { $0.min < $0.max })
    }
    #expect(SQFX.regler(14).isEmpty && SQFX.regler(30).isEmpty && SQFX.typName(35) == "Stereo Tap Delay")
}

@MainActor @Test func stereoFaderInDerBank() throws {
    var regler = SQRegler()
    let paar = SQPlatz(art: .input, nummer: 41, zweiter: 42)
    regler.belegen(1, mit: SQKanal(art: .aux, nummer: 1), bisher: [paar])
    #expect(regler.plaetze?[0] == paar)
    regler.verschieben(0, nach: 1, bisher: regler.plaetze ?? [])
    #expect(regler.plaetze?[1] == paar && regler.plaetze?.count == 2)
    regler.verschieben(1, nach: 9, bisher: [paar, SQPlatz(art: .aux, nummer: 1), SQPlatz(art: .aux, nummer: 2)])
    #expect(regler.plaetze?.map(\.nummer) == [41, 2, 1])
    #expect(try JSONDecoder().decode(SQRegler.self, from: JSONEncoder().encode(regler)) == regler)
}

@MainActor @Test func meterbridgeEigeneAuswahl() throws {
    var bereich = SQBereich(wahl: [SQPlatz(art: .aux, nummer: 2), SQPlatz(art: .input, nummer: 7)])
    #expect(bereich.kanaele(SQ()) == [SQKanal(art: .aux, nummer: 2), SQKanal(art: .input, nummer: 7)])
    // Ein Layer hat Vorrang, die Auswahl bleibt erhalten.
    bereich.ebene = 0
    #expect(bereich.kanaele(SQ()).isEmpty && bereich.wahl?.count == 2)
    #expect(try JSONDecoder().decode(SQBereich.self, from: JSONEncoder().encode(bereich)) == bereich)
}

@Test func playerUndRecorder() {
    // Mehrspur: scharf und Start liegen auf dem Recorder-Register.
    #expect(SQProtokoll.usb(2, multitrack: true, recorder: true) == [0xF7, 0x19, 0x19, 0x11, 2, 0xFF, 0, 0])
    #expect(SQProtokoll.usb(1, multitrack: false, recorder: true) == [0xF7, 0x19, 0x19, 0x0F, 1, 0xFF, 0, 0])
    #expect(SQProtokoll.wiedergabeModus(3) == [0xF7, 0x19, 0x19, 0x0E, 7, 3, 0, 0])
    #expect(SQ.SoftKey(nummer: 1, typ: 2, unter: 0).mute == SQKanal(art: .mutegroup, nummer: 1))
    #expect(SQ.SoftKey(nummer: 2, typ: 4, unter: 0).tempo)
}

@MainActor @Test func sicherungUndWiederherstellen() throws {
    let ordner = URL(fileURLWithPath: NSTemporaryDirectory() + "td-\(UUID())")
    let store = ConfigStore(datei: ordner.appending(path: "config.json"))
    let sicherung = ordner.appending(path: "sicherung.json")
    store.aendern { $0.pluginWerte["wetter"] = ["ort": "Kiel"] }
    try store.sichern(nach: sicherung)
    store.aendern { $0.pluginWerte["wetter"] = ["ort": "Bremen"] }
    try store.wiederherstellen(aus: sicherung)
    #expect(store.config.pluginWerte["wetter"]?["ort"] == "Kiel")
    #expect(FileManager.default.fileExists(atPath: ordner.appending(path: "config-vor-laden.json").path))
    // Fremde Dateien ändern nichts.
    let fremd = ordner.appending(path: "fremd.json")
    try Data("{\"name\": 1}".utf8).write(to: fremd)
    #expect(throws: (any Error).self) { try store.wiederherstellen(aus: fremd) }
    #expect(store.config.pluginWerte["wetter"]?["ort"] == "Kiel")
}

@MainActor @Test func sqSpektrum() {
    var paket: [UInt8] = [0x7F, 0x16, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 2 * 584)
    // Band 0 des Mittelwerts: −12 dB.
    (paket[6 + 2 * 320], paket[7 + 2 * 320]) = (0, 0x74)
    let sq = SQ()
    sq.meterUebernehmen(Data(paket))
    #expect(sq.spektrum()?.count == 31 && sq.spektrum()?[0] == -12 && sq.spektrum()?[1] == -100)
}

@MainActor @Test func gewaehlterKanal() {
    let sq = SQ()
    let vorher = (sq.wahl, sq.wahlTitel)
    defer { (sq.wahl, sq.wahlTitel) = vorher }
    sq.waehlen(SQTaste(funktion: .waehlen, nummer: 5, zweiter: 6), titel: "USB")
    #expect(sq.wahlTitel == "USB")
    let mute = sq.aufgeloest(SQTaste(funktion: .mute, gewaehlt: true))
    #expect(mute.kanaele.map(\.nummer) == [5, 6] && sq.aufgeloest(SQTaste(funktion: .mute, nummer: 2)).nummer == 2)
    #expect(sq.aufgeloest(SQRegler(gewaehlt: true)).nummer == 5)
    #expect(SQTaste(funktion: .waehlen).haltenGeste == .mute && SQTaste(funktion: .waehlen).tippenGeste == .funktion)
}
