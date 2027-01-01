import SwiftUI
import TouchDeckKit

final class SynologyErweiterung: TouchDeckPlugin {
    override var kennung: String { "synology" }
    override var name: String { "Synology NAS (Backup und Speicher)" }
    override var kacheln: [KachelArt] { [KachelArt(typ: "synology", name: "Synology NAS", breite: 8, hoehe: 9)] }
    override var freigaben: Set<String> { ["netz"] }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(SynologyKachel(daten: daten, kanal: Synology.aktuell.kanal))
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(WarnungAbschnitt(warnTage: daten.warnTage, hinweis: "Gilt für jede Backup-Aufgabe einzeln."))
    }

    override func ziel(_ typ: String) -> String? { SynoAdresse.basis(Synology.aktuell.zustand.adresse)?.absoluteString }
    override var einstellungenSymbol: String? { "externaldrive.connected.to.line.below" }
    override func einstellungen() -> AnyView { AnyView(SynologyVerbindung(kanal: Synology.aktuell.kanal)) }
    override var status: String { Synology.aktuell.zustand.eingerichtet ? "eingerichtet" : "nicht verbunden" }
}

@_cdecl("touchDeckSchnittstelle_SynologyPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_SynologyPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(SynologyErweiterung()).toOpaque()
}
