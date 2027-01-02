import SwiftUI
import TouchDeckKit

/// Frontend: zeichnet den Zustand und schickt Befehle.
struct ZaehlerKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    let kanal: Kanal

    var body: some View {
        Glas(ausrichtung: .center) {
            VStack(spacing: u) {
                Ueberschrift(text: daten.titel ?? "Zähler")
                Text("\(kanal.lesen(Int.self) ?? 0)").schrift(u, 6, .bold)
                Text("antippen").schrift(u, 1.6).foregroundStyle(Theme.gedimmt)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { kanal.senden("plus") }
        .task { await kanal.zuschauen() }
    }
}

final class HalloErweiterung: TouchDeckPlugin {
    override var kennung: String { "beispiel" }
    override var name: String { "Beispiel: Zähler" }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "beispiel.zaehler", name: "Zähler", breite: 5, hoehe: 5, wischbar: false)
            // Pflicht: ob und wann ein Ersatz an die Stelle treten darf, siehe README.
            .mit(.nie("zählt ohne Verbindung"))]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(ZaehlerKachel(daten: daten, kanal: ZaehlerDienst.aktuell.kanal))
    }
}

// Die beiden Einstiege heißen wie die Bibliothek („libHalloPlugin.dylib“ → „HalloPlugin“).
@_cdecl("touchDeckSchnittstelle_HalloPlugin")
public func schnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_HalloPlugin")
public func erzeugen() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(HalloErweiterung()).toOpaque()
}
