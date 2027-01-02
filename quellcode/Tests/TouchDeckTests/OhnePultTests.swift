import Foundation
import Testing
import TouchDeckKit
@testable import SQPlugin
@testable import TouchDeck

@MainActor private func b(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ typ: Kachel.Typ = .uhr) -> Baustein {
    Baustein(x: x, y: y, w: w, h: h, kachel: Kachel(typ: typ))
}

@MainActor @Test func nachbarnFuellenFreigegebenenPlatz() {
    pultAnmelden()
    var fader = b(24, 0, 2, 20, .sqFader)
    fader.weicht = true
    let l = Layout(name: "A", bausteine: [b(20, 0, 4, 5), b(19, 5, 5, 10), b(16, 15, 8, 5), fader, b(26, 0, 12, 20, .tasten)])
    let neu = l.ohneAusgefallene().bausteine
    #expect(neu.map(\.w) == [6, 7, 10, 12])
    #expect(neu.last?.x == 26)
}

@MainActor @Test func ohneNachbarnInDerBreiteWaechstDieHoehe() {
    pultAnmelden()
    var unten = b(0, 10, 10, 10, .sqBank)
    unten.weicht = true
    let neu = Layout(name: "A", bausteine: [b(0, 0, 10, 10), unten]).ohneAusgefallene().bausteine
    #expect(neu.map(\.h) == [20])
}

@MainActor @Test func ersatzStehtAnDerselbenStelleUndWirdGesichert() throws {
    pultAnmelden()
    var bridge = b(0, 0, 8, 5, .sqBridge)
    bridge.ersatz = Kachel(typ: .uhr)
    var l = Layout(name: "A", bausteine: [bridge])
    l.ohnePult = "x"
    #expect(l.ohneAusgefallene().bausteine.map(\.kachel.typ) == [.uhr])
    #expect(try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(l)) == l)
}

@MainActor @Test func ersatzLayoutWirdGezeigt() {
    pultAnmelden()
    var config = Config.standard
    config.layouts = [config.layouts[0], Layout(name: "Ohne", bausteine: [])]
    config.layouts[0].ohnePult = config.layouts[1].id
    #expect(config.angezeigt(pultFehlt: true, ausgefallen: []).id == config.layouts[1].id)
    config.layouts[0].ohnePult = "gibt es nicht"
    #expect(config.angezeigt(pultFehlt: true, ausgefallen: []).id == config.layouts[0].id)
}

@MainActor @Test func tastenfeldFuelltDenRest() {
    pultAnmelden()
    var fader = b(0, 26, 3, 22, .sqFader)
    fader.weicht = true
    let l = Layout(name: "A", format: Layout.hochkant,
                   bausteine: [fader, b(3, 26, 21, 5, .akku), b(3, 31, 21, 17, .tasten)])
    let neu = l.ohneAusgefallene().bausteine
    #expect(neu.map(\.x) == [0, 0])
    #expect(neu.map(\.w) == [24, 24])
}

/// Nur die ausgefallene Art wird ersetzt, erst nach zehn Sekunden, zurück sofort.
@Test @MainActor func ausfallErsetztNurDieBetroffeneKachel() throws {
    var wetter = Baustein(x: 0, y: 0, w: 4, h: 4, kachel: Kachel(typ: "haWert"))
    wetter.ersatz = Kachel(typ: .uhr)
    var nas = Baustein(x: 4, y: 0, w: 4, h: 4, kachel: Kachel(typ: "synology"))
    nas.ersatz = Kachel(typ: .kalender)
    var config = Config.standard
    config.layouts = [Layout(name: "A", bausteine: [wetter, nas])]
    config.aktivesLayout = config.layouts[0].id
    #expect(config.artenMitErsatz == ["haWert", "synology"])
    let datei = FileManager.default.temporaryDirectory.appending(path: "ausfall-\(UUID().uuidString).json")
    try JSONEncoder().encode(config).write(to: datei)
    defer { try? FileManager.default.removeItem(at: datei) }
    let store = ConfigStore(datei: datei)
    func typen() -> [Kachel.Typ] { store.gezeigt.bausteine.map(\.kachel.typ) }
    let start = Date()
    store.ausfaellePruefen(jetzt: start) { $0 == "synology" }
    #expect(typen() == ["haWert", "synology"])
    store.ausfaellePruefen(jetzt: start + 11) { $0 == "synology" }
    #expect(typen() == ["haWert", .kalender])
    store.bearbeitet = true
    #expect(typen() == ["haWert", "synology"])
    store.bearbeitet = false
    store.ausfaellePruefen(jetzt: start + 12) { _ in false }
    #expect(typen() == ["haWert", "synology"])
}

/// Vorgabe für Plugins: Jede Kachelart legt fest, ob und wann sie ersetzt werden darf.
@Test func jedeKachelartLegtDenErsatzFest() throws {
    let plugins = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Plugins").standardizedFileURL
    let dateien = try #require(FileManager.default.enumerator(at: plugins, includingPropertiesForKeys: nil))
    var arten = 0
    for case let datei as URL in dateien where datei.pathExtension == "swift" {
        let text = try String(contentsOf: datei, encoding: .utf8)
        let angelegt = text.components(separatedBy: "KachelArt(typ:").count - 1
        let festgelegt = [".mit(.nie(", ".mit(.beiAusfall(", ".ersatz = ."].reduce(0) { $0 + text.components(separatedBy: $1).count - 1 }
        #expect(festgelegt >= angelegt, "\(datei.lastPathComponent): Ersatzregel fehlt")
        arten += angelegt
    }
    #expect(arten > 20)
}

/// Nur auf Wunsch (TOUCHDECK_NETZTEST=1): echte Anfragen.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOUCHDECK_NETZTEST"] != nil))
@MainActor func erreichbarkeitErkenntAusfall() async throws {
    let da = "https://api.spotify.com/v1/", weg = "https://gibt-es-nicht.invalid/"
    for _ in 0..<2 {
        _ = Erreichbarkeit.fehlt(da, abstand: 1)
        _ = Erreichbarkeit.fehlt(weg, abstand: 1)
        try await Task.sleep(for: .seconds(4))
    }
    #expect(!Erreichbarkeit.fehlt(da, abstand: 1) && Erreichbarkeit.fehlt(weg, abstand: 1))
}
