import Foundation
import Testing
@testable import TouchDeck

@MainActor private func neuerStore() -> ConfigStore {
    ConfigStore(datei: FileManager.default.temporaryDirectory.appending(path: "seiten-\(UUID().uuidString)/config.json"))
}

private let zwei = Layout(name: "A", bausteine: [Baustein(x: 0, y: 0, w: 4, h: 5, kachel: Kachel(typ: .uhr))],
                          tasten: [["0": Taste(art: .medien, ziel: "vor")], ["1": Taste(art: .medien, ziel: "zurueck")]])

@Test func tastenseitenWerdenGanzeSeiten() throws {
    var alt = Config(layouts: [zwei])
    alt.version = 3
    let neu = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(alt))
    let l = neu.layouts[0]
    #expect(neu.version == 4 && l.seitenzahl == 2)
    #expect(l.alleSeiten.map(\.bausteine.count) == [1, 1])
    #expect(l.alleSeiten[0].bausteine[0].id != l.alleSeiten[1].bausteine[0].id)
    #expect(l.alleSeiten[0].tasten["0"]?.ziel == "vor" && l.alleSeiten[1].tasten["1"]?.ziel == "zurueck")
}

@Test func aenderungenTreffenNurDieGezeigteSeite() {
    var c = Config(layouts: [zwei.mitGanzenSeiten()])
    c.aktiveSeite = 1
    #expect(c.layout.tasten?.first?["1"] != nil)
    c.layoutAendern { $0.bausteine.removeAll(); $0.name = "B" }
    #expect(c.layout.bausteine.isEmpty && c.grundLayout.bausteine.count == 1 && c.grundLayout.name == "B")
    c.tasten[0]["2"] = Taste(art: .medien, ziel: "stumm")
    #expect(c.grundLayout.alleSeiten[1].tasten["2"] != nil && c.grundLayout.alleSeiten[0].tasten["2"] == nil)
}

@MainActor @Test func seitenAnlegenBlaetternLoeschen() throws {
    let store = neuerStore()
    let editor = LayoutEditor(store: store)
    let anfang = store.config.grundLayout
    editor.seiteKopieren()
    editor.seiteLeer()
    #expect(editor.seitenzahl == 3 && editor.seite == 2 && store.config.layout.bausteine.isEmpty)
    let tastatur = Tastatur(store: store, sq: SQ())
    tastatur.blaettern(1)
    #expect(tastatur.seite == 0 && store.config.layout.bausteine == anfang.bausteine)
    tastatur.blaettern(-1)
    #expect(tastatur.seite == 2)
    editor.seiteSchieben(-1)
    #expect(editor.seite == 1 && store.config.layout.bausteine.isEmpty)
    // Ein anderes Layout beginnt vorn.
    store.aendern { $0.layouts.append(Raster.mischen()); $0.aktivesLayout = $0.layouts.last!.id }
    #expect(store.config.aktiveSeite == 0)
}

@Test func formatGiltFuerAlleSeiten() {
    let hoch = zwei.mitGanzenSeiten().mitFormat(Layout.hochkant)
    #expect(hoch.istHochkant && hoch.seitenzahl == 2)
    let m = Raster.mischen(hochkant: true)
    for b in m.bausteine { #expect(m.frei(b), "\(b.kachel.typ)") }
}

@Test func modulFuerAlleSeiten() throws {
    let uhr = Baustein(id: "uhr", x: 0, y: 0, w: 4, h: 4, kachel: Kachel(typ: .uhr))
    let feld = Baustein(id: "feld", x: 24, y: 0, w: 14, h: 20, kachel: Kachel(typ: .tasten))
    let akku = Baustein(id: "akku", x: 4, y: 0, w: 4, h: 4, kachel: Kachel(typ: .akku))
    var l = Layout(name: "a", bausteine: [feld], tasten: [["0": Taste(art: .zurueck)]])
    l.weitere = [Seite(bausteine: [uhr, akku], tasten: ["1": Taste(art: .zurueck)])]

    // Von Seite 2 aus für alle: dort bleibt die Uhr, und sie steht auch auf Seite 1.
    var zwei = l.blatt(1)
    zwei.bausteine[0].alle = true
    l.blattSetzen(1, zwei)
    #expect(l.blatt(0).bausteine.map(\.id) == ["feld", "uhr"])
    #expect(l.blatt(1).bausteine.map(\.id) == ["akku", "uhr"])
    #expect(l.verdeckt(Baustein(x: 0, y: 0, w: 2, h: 2, kachel: Kachel(typ: .uhr))) == [1, 2])
    let gelesen = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(l))
    #expect(gelesen.gemeinsam?.map(\.id) == ["uhr"])

    // Ein Tastenfeld für alle zeigt überall dieselben Tasten; Seite 1 löschen lässt sie stehen.
    var eins = l.blatt(0)
    eins.bausteine[0].alle = true
    l.blattSetzen(0, eins)
    #expect(l.blatt(1).tasten?.first?.keys.sorted() == ["0"])
    l.seitenOrdnen { $0.removeFirst() }
    #expect(l.tasten?.first?.keys.sorted() == ["0"])
    #expect(l.blatt(0).bausteine.map(\.id) == ["akku", "feld", "uhr"])

    // Hochkant bleibt, was für alle gilt, gemeinsam.
    #expect(l.mitFormat(Layout.hochkant).gemeinsam?.count == 2)
}

@MainActor @Test func einzeltasteBringtIhreTasteMit() throws {
    let store = ConfigStore(datei: URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "einzel-\(UUID()).json"))
    store.aendern { c in
        c.layoutAendern { $0.bausteine = [Baustein(x: 0, y: 0, w: 3, h: 4, kachel: Kachel(typ: .einzeltaste))] }
    }
    let tastatur = Tastatur(store: store, sq: SQ())
    let platz = try #require(tastatur.einzelPlatz(store.gezeigt.bausteine[0].id))
    var taste = Taste(art: .adresse)
    taste.titel = "Web"
    tastatur.setzen(platz, taste)
    #expect(store.gezeigt.bausteine[0].kachel.taste == taste && tastatur.feld[String(platz)] == taste)
    let gelesen = try JSONDecoder().decode(Kachel.self, from: JSONEncoder().encode(store.gezeigt.bausteine[0].kachel))
    #expect(gelesen.taste == taste)
    tastatur.setzen(platz, nil)
    #expect(tastatur.feld[String(platz)] == nil)
}
