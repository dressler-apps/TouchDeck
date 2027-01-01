import SwiftUI
import TouchDeckKit

final class MesswerteErweiterung: TouchDeckPlugin {
    override var kennung: String { "messwerte" }
    override var name: String { "Mac-Messwerte" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "sensor", name: "Messwert", breite: 4, hoehe: 5, titel: "CPU", gruppe: .mac, farbe: "cyan",
                   werte: ["haupt": "cpu.last", "zweit": "cpu.temperatur"])]
    }
    override func takt(_ typen: Set<String>) { Messwerte.aktuell.sammeln(typen.contains("sensor")) }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(SensorKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView { AnyView(MesswertWahl(daten: daten)) }
    override func ziel(_ typ: String) -> String? { "app:com.apple.ActivityMonitor" }
    override var status: String { "\(Messwerte.aktuell.werte.count) Werte" }
    override func einmalLaden() async {
        for _ in 0..<5 {
            Messwerte.aktuell.messen()
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

@_cdecl("touchDeckSchnittstelle_MesswertePlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_MesswertePlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(MesswerteErweiterung()).toOpaque()
}
