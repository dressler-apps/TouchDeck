import SwiftUI
import TouchDeckKit

final class SynologyErweiterung: TouchDeckPlugin {
    override var kennung: String { "synology" }
    override var name: String { "Synology NAS (Backup und Speicher)" }
    override func ausgefallen(_ typ: String) -> Bool {
        let z = Synology.aktuell.zustand
        guard z.eingerichtet, let basis = SynoAdresse.basis(z.adresse) else { return false }
        return Erreichbarkeit.fehlt(basis.absoluteString)
    }
    override var kacheln: [KachelArt] { [KachelArt(typ: "synology", name: "Synology NAS", breite: 8, hoehe: 9)
            .mit(.beiAusfall("NAS nicht erreichbar"))] }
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
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_SynologyPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(SynologyErweiterung()).toOpaque()
}
