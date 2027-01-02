import SwiftUI
import TouchDeckKit

final class NachrichtenErweiterung: TouchDeckPlugin {
    override var kennung: String { "nachrichten" }
    override var name: String { "Nachrichten und WhatsApp" }
    override var kacheln: [KachelArt] { [KachelArt(typ: "nachrichten", name: "Nachrichten und WhatsApp", breite: 8, hoehe: 11)
            .mit(.nie("öffnet die Programme"))] }
    override var freigaben: Set<String> { ["vollzugriff", "kontakte"] }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(NachrichtenKachel(daten: daten, kanal: NachrichtenDienst.aktuell.kanal))
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(NachrichtenEinstellungen(daten: daten))
    }
}

@_cdecl("touchDeckSchnittstelle_NachrichtenPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_NachrichtenPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(NachrichtenErweiterung()).toOpaque()
}
