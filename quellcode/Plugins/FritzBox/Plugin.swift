import SwiftUI
import TouchDeckKit

final class FritzboxErweiterung: TouchDeckPlugin {
    override var kennung: String { "fritzbox" }
    override var name: String { "FRITZ!Box (Internetverbindung)" }
    override func ausgefallen(_ typ: String) -> Bool {
        Erreichbarkeit.fehlt(FritzAdresse.oberflaeche(FritzDienst.aktuell.zustand.adresse) ?? "")
    }
    override var kacheln: [KachelArt] { [KachelArt(typ: "fritzbox", name: "FRITZ!Box", breite: 8, hoehe: 8)
            .mit(.beiAusfall("FRITZ!Box nicht erreichbar"))] }
    override var freigaben: Set<String> { ["netz"] }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(FritzKachel(daten: daten, kanal: FritzDienst.aktuell.kanal))
    }

    /// Alles steht bei der Kachel, deshalb gibt es keine eigene Unterseite in den Einstellungen der App.
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(FritzEinstellungen(kanal: FritzDienst.aktuell.kanal))
    }

    override func ziel(_ typ: String) -> String? { FritzAdresse.oberflaeche(FritzDienst.aktuell.zustand.adresse) }
    override var status: String { FritzDienst.aktuell.zustand.adresse }
    override func einmalLaden() async { await FritzDienst.aktuell.abfragen() }
}

@_cdecl("touchDeckSchnittstelle_FritzboxPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_FritzboxPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(FritzboxErweiterung()).toOpaque()
}
