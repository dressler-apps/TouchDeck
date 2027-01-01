import CoreGraphics
import Testing
import TouchDeckKit
@testable import AbfahrtenPlugin
@testable import ClaudePlugin
@testable import DevonthinkPlugin
@testable import HomeAssistantPlugin
@testable import KalenderPlugin
@testable import MacPlugin
@testable import NachrichtenPlugin
@testable import SpotifyPlugin
@testable import SynologyPlugin
@testable import TimeMachinePlugin
@testable import WetterPlugin
@testable import ZeitPlugin
@testable import TouchDeck

@Test func kachelschriftWaechstMit() {
    // Übliche Größe einer Messwert-Kachel, doppelte Größe und eine, die viel zu flach ist.
    let normal = Kachelschrift.faktor("sensor", CGSize(width: 262, height: 228), 10)
    #expect(normal > 1.2 && normal < Kachelschrift.hoechstens)
    #expect(Kachelschrift.faktor("sensor", CGSize(width: 600, height: 600), 10) == Kachelschrift.hoechstens)
    #expect(Kachelschrift.faktor("sensor", CGSize(width: 600, height: 80), 10) == 1)
}

@Test func kachelschriftLaesstAndereInRuhe() {
    // Diese Kacheln passen sich selbst an oder haben feste Plätze.
    for typ in ["fritzbox", "wetter", "kalender", "fader", "unbekannt"] {
        #expect(Kachelschrift.faktor(typ, CGSize(width: 900, height: 900), 10) == 1)
    }
    #expect(Kachelschrift.faktor("sensor", CGSize(width: 100, height: 100), 0) == 1)
}

/// Ein Tippfehler in der Tabelle bliebe sonst unbemerkt.
@MainActor @Test func kachelschriftKenntNurEchteKacheln() {
    let plugins: [TouchDeckPlugin] = [
        MacErweiterung(), ZeitErweiterung(), KalenderErweiterung(), AbfahrtenErweiterung(), SynologyErweiterung(),
        DevonthinkErweiterung(), TimeMachineErweiterung(), NachrichtenErweiterung(), HomeAssistantErweiterung(),
        ClaudeErweiterung(), SpotifyErweiterung(), WetterErweiterung(),
    ]
    let bekannt = Set(plugins.flatMap { [$0] + $0.teile }.flatMap(\.kacheln).map(\.typ))
    #expect(Set(Kachelschrift.grundmass.keys).subtracting(bekannt).isEmpty)
}
