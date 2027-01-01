import SwiftUI
import TouchDeckKit

final class SpeicherErweiterung: TouchDeckPlugin {
    override var kennung: String { "speicher" }
    override var name: String { "Speicher (Laufwerke)" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "laufwerke", name: "Speicher", breite: 4, hoehe: 5, titel: "Speicher", gewicht: 1.15, gruppe: .mac,
                   werte: ["laufwerke": "/"])]
    }
    override func takt(_ typen: Set<String>) { Laufwerke.aktuell.sammeln(typen.contains("laufwerke")) }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(LaufwerkeKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView { AnyView(LaufwerkWahl(daten: daten)) }
    override func ziel(_ typ: String) -> String? { "app:com.apple.DiskUtility" }
    override var status: String { "\(Laufwerke.aktuell.laufwerke.count) Laufwerke" }
    override func einmalLaden() async {
        Laufwerke.aktuell.messen()
        try? await Task.sleep(for: .seconds(1))
        Laufwerke.aktuell.messen()
    }
}

@_cdecl("touchDeckSchnittstelle_SpeicherPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_SpeicherPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(SpeicherErweiterung()).toOpaque()
}
