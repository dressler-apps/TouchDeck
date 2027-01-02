import SwiftUI
import TouchDeckKit

final class DevonthinkErweiterung: TouchDeckPlugin {
    override var kennung: String { "devonthink" }
    override var name: String { "DEVONthink (Backup mit DTBackup)" }
    override var kacheln: [KachelArt] { [KachelArt(typ: "sicherungsstatus", name: "DEVONthink-Backup", breite: 5, hoehe: 7)
            .mit(.nie("zeigt den letzten Stand auf diesem Mac"))] }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(SicherungsstatusKachel(daten: daten, kanal: SicherungsDienst.fuer(daten.datei).kanal))
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(SicherungsEinstellungen(daten: daten))
    }

    override func ziel(_ typ: String) -> String? { "app:com.DTBackup.devonthink.backup.manager" }
}

@_cdecl("touchDeckSchnittstelle_DevonthinkPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_DevonthinkPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(DevonthinkErweiterung()).toOpaque()
}
