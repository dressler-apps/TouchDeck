import SwiftUI
import TouchDeckKit

final class AkkuErweiterung: TouchDeckPlugin {
    override var kennung: String { "akku" }
    override var name: String { "Akkustand" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "akku", name: "Akku (Tastatur, Maus)", breite: 5, hoehe: 7, gruppe: .mac)
            .mit(.nie("geht immer"))] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(AkkuKachel(daten: daten)) }
    override func ziel(_ typ: String) -> String? { "x-apple.systempreferences:com.apple.BluetoothSettings" }
}
