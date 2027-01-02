import SwiftUI
import TouchDeckKit

final class TimeMachineErweiterung: TouchDeckPlugin {
    override var kennung: String { "timemachine" }
    override var name: String { "Time Machine" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "timemachine", name: "Time Machine", breite: 8, hoehe: 9, gruppe: .mac)
            .mit(.nie("zeigt den letzten Stand auf diesem Mac"))] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(TimeMachineKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(WarnungAbschnitt(warnTage: daten.warnTage, hinweis: "Gilt für jedes Ziel einzeln: Ist eines überfällig, blinkt die Kachel."))
    }
    override func ziel(_ typ: String) -> String? { "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension" }
}

@_cdecl("touchDeckSchnittstelle_TimeMachinePlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_TimeMachinePlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(TimeMachineErweiterung()).toOpaque()
}
