import Foundation
import Testing
@testable import TouchDeck
@testable import WetterPlugin

private var berlin: Calendar {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return k
}

private func zeit(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

@Test func sonneInHamburgAmKuerzestenTag() throws {
    let lauf = Himmel.tageslauf(zeit("2026-12-21T12:00:00+01:00"), breite: 53.55, laenge: 10.0, kalender: berlin)
    // Kalenderwerte für Hamburg: Aufgang 8:36, Untergang 16:02.
    #expect(abs(try #require(lauf.aufgang).timeIntervalSince(zeit("2026-12-21T08:36:00+01:00"))) < 180)
    #expect(abs(try #require(lauf.untergang).timeIntervalSince(zeit("2026-12-21T16:02:00+01:00"))) < 180)
    #expect(lauf.goldeneStunden.count == 2)
}

@Test func mondphaseBeiBekanntemVollmond() {
    // Vollmond am 24.12.2026 um 1:28 UTC.
    #expect(abs(Himmel.mondphase(zeit("2026-12-24T01:28:00Z")) - 0.5) < 0.03)
}

@Test func flugampelNachGrenzwerten() {
    let g = Fluggrenzen()
    var s = Wetterstunde(zeit: Date(), temperatur: 5, wind: 10, boeen: 20, regenrisiko: 10)
    #expect(g.bewerten(s) == .ok)
    s.boeen = 30
    #expect(g.bewerten(s) == .bedingt)
    s.wind = 35
    #expect(g.bewerten(s) == .nein)
}

@Test func tageWerdenZusammengefasst() {
    let stunden = (0..<48).map {
        Wetterstunde(zeit: zeit("2026-12-21T00:00:00+01:00") + Double($0) * 3600, temperatur: Double($0 % 24),
                     wolken: 40, wind: $0 < 24 ? 40 : 5, boeen: 10, niederschlag: 0,
                     sonne: (34..<37).contains($0) ? 30 : 0, regenrisiko: 5)
    }
    let tage = Wettertag.bilden(aus: stunden, jetzt: zeit("2026-12-21T20:00:00+01:00"), anzahl: 7,
                                grenzen: Fluggrenzen(), kp: 2, breite: 53.55, laenge: 10, kalender: berlin)
    #expect(tage.count == 2)
    #expect(tage[0].flug == nil) // heute schon dunkel
    #expect(tage[1].flug == .ok)
    #expect(tage[1].sonne == 1.5 && tage[1].sonnig)
    #expect(tage[0].sonne == 0 && !tage[0].sonnig)
    #expect(tage[0].hoch == 23 && tage[0].tief == 0)
}

@Test func sonneAusZweiPrognosen() {
    let a = Date(timeIntervalSince1970: 3600), b = Date(timeIntervalSince1970: 7200)
    let antwort: [String: Any] = ["hourly": ["time": [3600, 7200], "sunshine_duration": [3600, NSNull()] as [Any]]]
    let stunden = [Wetterstunde(zeit: a, sonne: 20), Wetterstunde(zeit: b, sonne: 10)]
    let neu = Wetterdienst.sonneMitteln(stunden, mit: Wetterdienst.sonnenminuten(antwort))
    #expect(neu.map(\.sonne) == [40, 10])
    #expect(Wetterlage.regen.mitSonne(wolken: 90) == .sonneRegen && Wetterlage.bewoelkt.mitSonne(wolken: 90) == .heiterBisWolkig)
    #expect(Wetterlage.heiterBisWolkig.mitSonne(wolken: 30) == .heiter)
}

@Test func windspanneVomWindBisZurBoee() {
    let mittag = Date(timeIntervalSince1970: 1_798_455_600) // 28.12.2026, 12 Uhr in Hamburg
    let stunden = [Wetterstunde(zeit: mittag, wind: 20.4, boeen: 44.5), Wetterstunde(zeit: mittag + 3600, wind: 24, boeen: 48.2)]
    let tag = Wettertag.bilden(aus: stunden, jetzt: mittag, anzahl: 1, grenzen: Fluggrenzen(), kp: nil, breite: 53.55, laenge: 10)
    #expect(tag.first?.wind == 20...48)
}

@Test func rahmenNurMitSonneUndFlug() {
    var tag = Wettertag(datum: .now, lage: .sonnig, flug: .bedingt, sonne: 1)
    #expect(tag.umrandet)
    tag.flug = .nein
    #expect(!tag.umrandet)
    (tag.flug, tag.sonne) = (.ok, 0.5)
    #expect(!tag.umrandet)
}

@Test func verlaufNimmtSummenAusDerFolgestunde() {
    let start = zeit("2026-12-21T00:00:00+01:00")
    let stunden: [Wetterstunde] = (0..<25).map { (i: Int) -> Wetterstunde in
        var s = Wetterstunde(zeit: start + Double(i) * 3600, temperatur: Double(i), wind: 10, regenrisiko: 5)
        s.boeen = i == 2 ? 50 : 15
        s.niederschlag = i == 2 ? 1.5 : 0
        s.sonne = i == 1 ? 30 : 0
        return s
    }
    let je1 = Abschnitt.bilden(aus: stunden, tag: start, schritt: 1, grenzen: Fluggrenzen(), kalender: berlin)
    #expect(je1.count == 24)
    #expect(je1[0].sonne == 0.5 && je1[1].niederschlag == 1.5 && je1[1].boeen == 50)
    #expect(je1[0].flug == .ok && je1[1].flug == .nein)
    let je3 = Abschnitt.bilden(aus: stunden, tag: start, schritt: 3, grenzen: Fluggrenzen(), kalender: berlin)
    #expect(je3.count == 8)
    #expect(je3[0].niederschlag == 1.5 && je3[0].boeen == 50 && je3[0].temperatur == 0)
}

@Test func sonnenstundeZeigtSonne() {
    var a = Abschnitt(zeit: .now, symbol: "cloudy", sonne: 0.1)
    #expect(a.lage == .bewoelkt)
    a.sonne = 0.5
    #expect(a.lage == .heiterBisWolkig)
    a.symbol = "rain"
    #expect(a.lage == .sonneRegen)
}
