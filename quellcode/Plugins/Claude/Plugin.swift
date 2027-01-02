import SwiftUI
import TouchDeckKit

final class ClaudeErweiterung: TouchDeckPlugin {
    override var kennung: String { "claude" }
    override var name: String { "Claude-Verbrauch" }
    override func ausgefallen(_ typ: String) -> Bool { Erreichbarkeit.fehlt("https://api.anthropic.com/") }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "claude", name: "Claude-Verbrauch", breite: 7, hoehe: 5, titel: "Claude", gewicht: 1.7)
            .mit(.beiAusfall("Ohne Verbindung zu Claude"))]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(ClaudeKachel(daten: daten, kanal: ClaudeDienst.aktuell.kanal))
    }

    override func ziel(_ typ: String) -> String? { "app:com.anthropic.claudefordesktop" }

    override var status: String {
        let z = ClaudeDienst.aktuell.zustand
        guard let stand = z.stand else { return z.meldung }
        return [("Session", stand.session), ("Woche", stand.woche)].map { name, g in
            name + " " + (g.map { "\(Int($0.prozent.rounded())) %" } ?? "–")
                + (g?.zuruecksetzen.map { " (" + ClaudeStand.restzeit(bis: $0, ab: Date()) + ")" } ?? "")
        }.joined(separator: ", ")
    }

    override func einmalLaden() async { await ClaudeDienst.aktuell.abfragen() }
}

@_cdecl("touchDeckSchnittstelle_ClaudePlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_ClaudePlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ClaudeErweiterung()).toOpaque()
}
