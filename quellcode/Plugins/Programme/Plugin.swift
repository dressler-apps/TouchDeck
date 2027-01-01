import SwiftUI
import TouchDeckKit

final class ProgrammeErweiterung: TouchDeckPlugin {
    override var kennung: String { "programme" }
    override var name: String { "Programme nach Last" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "programme", name: "Programme (Last)", breite: 8, hoehe: 9, gruppe: .mac)] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(ProgrammeKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(Section("Verhalten") { Text("Gedrückt halten beendet ein Programm, nach Rückfrage.").foregroundStyle(.secondary) })
    }
    override func ziel(_ typ: String) -> String? { "app:com.apple.ActivityMonitor" }
}

@_cdecl("touchDeckSchnittstelle_ProgrammePlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_ProgrammePlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ProgrammeErweiterung()).toOpaque()
}
