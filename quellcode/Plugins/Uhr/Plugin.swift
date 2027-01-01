import SwiftUI
import TouchDeckKit

final class UhrErweiterung: TouchDeckPlugin {
    override var kennung: String { "uhr" }
    override var name: String { "Uhr" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "uhr", name: "Uhr", breite: 4, hoehe: 5, titel: "Uhr", gruppe: .alltag)] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(UhrKachel()) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(Text("Die Uhr hat nichts einzustellen.").foregroundStyle(.secondary))
    }
    override func ziel(_ typ: String) -> String? { "app:com.apple.clock" }
}

@_cdecl("touchDeckSchnittstelle_UhrPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_UhrPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(UhrErweiterung()).toOpaque()
}
