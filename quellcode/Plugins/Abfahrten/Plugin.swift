import SwiftUI
import TouchDeckKit

final class AbfahrtenErweiterung: TouchDeckPlugin {
    override var kennung: String { "abfahrten" }
    override var name: String { "Abfahrten (Bus und Bahn)" }
    override var grundstock: Bool { true }
    override func ausgefallen(_ typ: String) -> Bool { Erreichbarkeit.fehlt("https://api.transitous.org/", abstand: 60) }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "abfahrten", name: "Abfahrten (Bus und Bahn)", breite: 9, hoehe: 9, gruppe: .draussen)
            .mit(.beiAusfall("Ohne Verbindung zu den Fahrplänen"))]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(AbfahrtenKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(AbfahrtenEinstellungen(daten: daten))
    }
    override func ziel(_ typ: String) -> String? { "https://www.bahn.de" }
}

private struct AbfahrtenEinstellungen: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Start") {
            HaltestellenWahl(hinweis: "Haltestelle und Ort") { h in
                var neu = daten
                neu.werte["haltestelle"] = h.id
                neu.titel = h.name
                daten = neu
            }
        }
        Section("Zielort") {
            if let ziel = daten.werte["zielName"] {
                LabeledContent("Nach") { Text(ziel) }
                Button("Ohne Zielort (alle Abfahrten)") {
                    var neu = daten
                    neu.werte["ziel"] = nil
                    neu.werte["zielName"] = nil
                    daten = neu
                }
            }
            HaltestellenWahl(hinweis: "Ort, Adresse oder Haltestelle", orte: true) { h in
                var neu = daten
                neu.werte["ziel"] = h.id
                neu.werte["zielName"] = h.name
                daten = neu
            }
        }
        Section("Anzeige") {
            Toggle("Uhrzeit zeigen", isOn: Binding { daten.werte["uhrzeit"] != nil } set: { daten.werte["uhrzeit"] = $0 ? "1" : nil })
        }
    }
}

@_cdecl("touchDeckSchnittstelle_AbfahrtenPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_AbfahrtenPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(AbfahrtenErweiterung()).toOpaque()
}
