import SwiftUI
import TouchDeckKit

final class TonErweiterung: TouchDeckPlugin {
    override var kennung: String { "ton" }
    override var name: String { "Lautstärke" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "ton", name: "Ton: Lautstärke und Geräte", breite: 8, hoehe: 7, wischbar: false, gruppe: .mac)] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(TonKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView { AnyView(TonEinstellungen(daten: daten)) }
    override func ziel(_ typ: String) -> String? { "x-apple.systempreferences:com.apple.Sound-Settings.extension" }
}

private struct TonEinstellungen: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Inhalt") {
            Toggle("Nur regelbare Geräte zeigen",
                   isOn: Binding { daten.darstellung == "regelbar" } set: { daten.darstellung = $0 ? "regelbar" : nil })
        }
    }
}

@_cdecl("touchDeckSchnittstelle_TonPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_TonPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(TonErweiterung()).toOpaque()
}
