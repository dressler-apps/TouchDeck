import Foundation
import Testing
@testable import FritzboxPlugin

/// Antwort, wie die Box sie schickt, mit ausgedachten Werten.
private func antwort(_ werte: [String: String]) -> Data {
    let inhalt = werte.map { "<\($0.key)>\($0.value)</\($0.key)>" }.joined(separator: "\n")
    return Data("""
    <?xml version="1.0"?>
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:Response xmlns:u="urn:test">
    \(inhalt)
    </u:Response></s:Body></s:Envelope>
    """.utf8)
}

private let raten = [
    "NewByteSendRate": "125000", "NewByteReceiveRate": "1250000",
    "NewTotalBytesReceived": "2040897580", "NewX_AVM_DE_TotalBytesReceived64": "1131617296428",
    "NewX_AVM_DE_TotalBytesSent64": "58432494581", "NewX_AVM_DE_WANAccessType": "Fiber",
    "NewX_AVM_DE_Layer1UpstreamMaxBitRate64": "1250000000", "NewX_AVM_DE_Layer1DownstreamMaxBitRate64": "2500000000",
]

@Test func fritzboxStandAusAntworten() throws {
    let gelesen = try FritzAbfrage.auswerten(antwort(raten), status: 200)
    #expect(gelesen == raten)
    let s = try #require(FritzStand.lesen(raten: gelesen, leitung: ["NewPhysicalLinkStatus": "Up"],
                                          verbindung: ["NewConnectionStatus": "Connected", "NewUptime": "1273326"]))
    // Die Box nennt Bytes, die Kachel zeigt Bit.
    #expect(s.verbunden && s.leitungAktiv && s.dauer == 1_273_326 && s.runter == 10e6 && s.rauf == 1e6)
    // Der Zähler mit 64 Bit zählt, der alte ist längst übergelaufen.
    #expect(s.empfangen == 1_131_617_296_428 && s.art == "Glasfaser" && s.leitungRunter == 2.5e9)
}

@Test func fritzboxGetrenntUndUnvollstaendig() throws {
    let s = try #require(FritzStand.lesen(raten: raten, leitung: ["NewPhysicalLinkStatus": "Down"],
                                          verbindung: ["NewConnectionStatus": "Disconnected", "NewUptime": "0"]))
    #expect(!s.verbunden && !s.leitungAktiv && s.dauer == nil)
    #expect(FritzStand.lesen(raten: [:], leitung: [:], verbindung: ["NewConnectionStatus": "Connected"]) == nil)
    #expect(FritzStand.lesen(raten: raten, leitung: [:], verbindung: [:]) == nil)
    // Ältere Boxen nennen weder Leitungsart noch große Zähler.
    let alt = try #require(FritzStand.lesen(raten: ["NewByteSendRate": "0", "NewByteReceiveRate": "0"],
                                            leitung: ["NewLayer1DownstreamMaxBitRate": "50000000"],
                                            verbindung: ["NewConnectionStatus": "Connected"]))
    #expect(alt.leitungRunter == 50e6 && alt.leitungRauf == nil && alt.empfangen == nil && alt.art == nil)
}

@Test func fritzboxFehlerantworten() {
    #expect(throws: FritzFehler.abgelehnt) { try FritzAbfrage.auswerten(Data("<HTML>401".utf8), status: 401) }
    #expect(throws: FritzFehler.abgelehnt) { try FritzAbfrage.auswerten(antwort(["errorCode": "606"]), status: 500) }
    #expect(throws: FritzFehler.abgeschaltet) { try FritzAbfrage.auswerten(antwort(["errorCode": "401"]), status: 500) }
    #expect(throws: FritzFehler.abgeschaltet) { try FritzAbfrage.auswerten(Data(), status: 404) }
    #expect(throws: FritzFehler.unlesbar) { try FritzAbfrage.auswerten(Data("kein xml".utf8), status: 200) }
}

@Test func fritzboxGeraet() {
    #expect(FritzGeraet.lesen(["NewUpTime": "90000", "NewSoftwareVersion": "279.08.55"]) == FritzGeraet(laufzeit: 90000, version: "8.55"))
    #expect(FritzGeraet.lesen(["NewUpTime": "5"])?.version == "")
    #expect(FritzGeraet.lesen([:]) == nil)
}

@Test func fritzboxAdressen() {
    #expect(FritzAdresse.rechner(" http://fritz.box/start ") == "fritz.box" && FritzAdresse.rechner("10.0.0.1") == "10.0.0.1")
    #expect(FritzAdresse.rechner("  ") == nil && FritzAdresse.rechner("http://[fd00::1]/") == "fd00::1")
    #expect(FritzAdresse.oberflaeche("fd00::1") == "http://[fd00::1]" && FritzAdresse.oberflaeche("fritz.box") == "http://fritz.box")
    for ip in ["10.1.2.3", "172.16.0.1", "172.31.0.1", "192.168.0.1", "169.254.1.1", "fd00::1", "fc12:3::4"] { #expect(FritzAdresse.privat(ip), "\(ip)") }
    for ip in ["203.0.113.5", "172.15.0.1", "172.32.0.1", "192.169.0.1", "10.0.0", "10.0.0.256", "fritz.box", "", "2001:db8::1", "::1"] {
        #expect(!FritzAdresse.privat(ip), "\(ip)")
    }
}

/// Eine öffentliche Adresse wird abgelehnt, bevor eine Anfrage hinausgeht.
@Test func fritzboxFragtNurImHeimnetz() async {
    await #expect(throws: FritzFehler.fremd("203.0.113.5")) { _ = try await FritzAbfrage(adresse: "203.0.113.5") }
}

@MainActor @Test func fritzboxSchriftWaechstMitDerKachel() {
    #expect(FritzKachel.vergroesserung(CGSize(width: 480, height: 260), 10) == 1)
    #expect(FritzKachel.vergroesserung(CGSize(width: 720, height: 390), 10) == 1.5)
    // Die knappere Seite entscheidet, und nach unten wie oben ist Schluss.
    #expect(FritzKachel.vergroesserung(CGSize(width: 9000, height: 260), 10) == 1)
    #expect(FritzKachel.vergroesserung(CGSize(width: 10, height: 10), 10) == 0.8)
    #expect(FritzKachel.vergroesserung(CGSize(width: 9000, height: 9000), 10) == 2 && FritzKachel.vergroesserung(.zero, 0) == 1)
}

/// Eingerichtet wird an der Kachel, nicht auf einer Unterseite der App.
@MainActor @Test func fritzboxOhneEigeneUnterseite() {
    #expect(FritzboxErweiterung().einstellungenSymbol == nil)
}

@Test func fritzboxTexte() {
    #expect(FritzText.auslastung(50e6, tarif: 100, leitung: 1e9) == 0.5)
    #expect(FritzText.auslastung(50e6, tarif: nil, leitung: 1e9) == 0.05)
    #expect(FritzText.auslastung(200e6, tarif: 100, leitung: nil) == 1)
    #expect(FritzText.auslastung(1, tarif: nil, leitung: nil) == nil && FritzText.auslastung(1, tarif: nil, leitung: 0) == nil)
    #expect(FritzText.tarif("62,5") == 62.5 && FritzText.tarif("") == nil && FritzText.tarif("-1") == nil && FritzText.tarif("inf") == nil)
    #expect(FritzText.dauer(1_273_326) == "14 T 17 Std" && FritzText.dauer(3_720) == "1 Std 2 Min" && FritzText.dauer(59) == "0 Min")
    #expect(FritzText.anschluss(art: "DSL", version: "8.55") == "DSL · FRITZ!OS 8.55")
    #expect(FritzText.anschluss(art: "DSL", version: "") == "DSL" && FritzText.anschluss(art: nil, version: nil).isEmpty)
    #expect(FritzText.rate(10e6) == "10,0" && FritzText.rate(940e6) == "940")
    #expect(FritzText.menge(1_131_617_296_428) == "1,13 TB" && FritzText.menge(58_432_494_581) == "58 GB")
}
