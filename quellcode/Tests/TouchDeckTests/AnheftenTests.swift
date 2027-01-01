import AppKit
import Testing
@testable import TouchDeck

private let schirm = CGRect(x: 0, y: 0, width: 1920, height: 1080)
private let platz = CGRect(x: 0, y: 0, width: 1920, height: 1050)
private let deck = CGRect(x: 300, y: 200, width: 1200, height: 480)

@Test func randlageIstBuendig() {
    #expect(Randlage.offen(deck, .links, in: platz) == CGRect(x: 0, y: 200, width: 1200, height: 480))
    #expect(Randlage.offen(deck, .rechts, in: platz).maxX == 1920)
    #expect(Randlage.offen(deck, .oben, in: platz).maxY == 1050)
    #expect(Randlage.offen(deck, .unten, in: platz).minY == 0)
    // Ragt das Deck hinaus, kommt es ganz auf den Bildschirm.
    #expect(Randlage.offen(deck.offsetBy(dx: 0, dy: 900), .links, in: platz).maxY == 1050)
}

@Test func laschePasstZumDeck() {
    for rand in Bildschirmrand.allCases {
        let offen = Randlage.offen(deck, rand, in: platz)
        let lasche = Randlage.lasche(zu: offen, rand, in: platz)
        // Sonst ginge das Deck unter dem Zeiger gleich wieder zu.
        #expect(offen.contains(lasche))
    }
}

@Test func eingefahrenLiegtDasDeckDraussen() {
    for rand in Bildschirmrand.allCases {
        let offen = Randlage.offen(deck, rand, in: platz)
        let weg = Randlage.draussen(offen, rand, schirm: schirm, nachbarn: [])
        #expect(weg.map { $0.intersects(schirm) } == false)
    }
    // Über einen Bildschirm, der dort anschließt, fliegt es nicht.
    let rechts = Randlage.offen(deck, .rechts, in: platz)
    #expect(Randlage.draussen(rechts, .rechts, schirm: schirm, nachbarn: [schirm.offsetBy(dx: 1920, dy: 0)]) == nil)
}

@Test func anheftenWirdGespeichert() throws {
    var c = Config.standard
    #expect(c.angeheftet == nil)
    c.angeheftet = .rechts
    #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c)).angeheftet == .rechts)
}

/// Der ganze Ablauf mit echtem Fenster und gedachtem Zeiger.
@MainActor
@Test(.enabled(if: !NSScreen.screens.isEmpty)) func anheftungFaehrtEinUndAus() {
    _ = NSApplication.shared
    let fenster = NSPanel(contentRect: CGRect(x: 200, y: 200, width: 400, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
    fenster.isReleasedWhenClosed = false
    let a = Anheftung(fenster: fenster)
    var ort = CGPoint(x: -99_999, y: -99_999), gehalten = true
    a.animiert = { false }
    a.zeiger = { (ort, false) }
    a.gehalten = { gehalten }
    func pruefen() { for _ in 0..<5 { a.pruefen() } }

    a.anheften(an: .links)
    pruefen()
    #expect(a.offen)
    gehalten = false
    pruefen()
    #expect(!a.offen && !fenster.isVisible)

    a.ausfahren()
    #expect(a.offen && fenster.isVisible)
    ort = CGPoint(x: fenster.frame.midX, y: fenster.frame.midY)
    pruefen()
    #expect(a.offen)
    ort = CGPoint(x: -99_999, y: -99_999)
    pruefen()
    #expect(!a.offen)

    // Über das Menü geöffnet, bleibt es offen, bis der Zeiger einmal darauf war.
    a.sofortOeffnen()
    pruefen()
    #expect(a.offen)

    a.loesen()
    pruefen()
    #expect(!a.aktiv && fenster.isVisible)
    fenster.orderOut(nil)
}
