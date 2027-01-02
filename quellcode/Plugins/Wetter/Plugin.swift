import SwiftUI
import TouchDeckKit

extension EnvironmentValues {
    @Entry var fluggrenzen = Fluggrenzen()
    @Entry var wettertage = 7
    @Entry var drohnenwetter = true
}

/// Die globalen Einstellungen: Ort, Länge der Vorschau und die Grenzwerte der Flugampel.
@MainActor enum WetterWerte {
    static let grenzen: [(name: String, titel: String, pfad: WritableKeyPath<Fluggrenzen, Double> & Sendable, einheit: String, bereich: ClosedRange<Double>)] = [
        ("windGelb", "Wind gelb ab", \.windGelb, "km/h", 0...100), ("windRot", "Wind rot ab", \.windRot, "km/h", 0...100),
        ("boeenGelb", "Böen gelb ab", \.boeenGelb, "km/h", 0...150), ("boeenRot", "Böen rot ab", \.boeenRot, "km/h", 0...150),
        ("regenGelb", "Regenrisiko gelb ab", \.regenGelb, "%", 0...100), ("regenRot", "Regenrisiko rot ab", \.regenRot, "%", 0...100),
        ("temperaturRot", "Rot unter", \.temperaturRot, "°C", -30...10), ("kpGelb", "Kp gelb ab", \.kpGelb, "", 1...9),
    ]

    static var alle: [String: String] { Wirt.werte("wetter") }
    static var ort: String { alle["ort"] ?? "" }
    static var tage: Int { min(max(alle["tage"].flatMap(Int.init) ?? 7, 1), 7) }
    static var drohne: Bool { alle["drohne"] != "0" }
    static var flug: Fluggrenzen { grenzwerte(alle) }

    nonisolated static func grenzwerte(_ werte: [String: String]) -> Fluggrenzen {
        var g = Fluggrenzen()
        let pfade: [String: WritableKeyPath<Fluggrenzen, Double>] = [
            "windGelb": \.windGelb, "windRot": \.windRot, "boeenGelb": \.boeenGelb, "boeenRot": \.boeenRot,
            "regenGelb": \.regenGelb, "regenRot": \.regenRot, "temperaturRot": \.temperaturRot, "kpGelb": \.kpGelb,
        ]
        for (name, pfad) in pfade { if let wert = werte[name].flatMap(Double.init) { g[keyPath: pfad] = wert } }
        return g
    }

    static func setzen(_ name: String, _ wert: String?) {
        var w = alle
        w[name] = wert
        Wirt.werteSetzen("wetter", w)
    }
}

final class WetterErweiterung: TouchDeckPlugin {
    override var kennung: String { "wetter" }
    override var name: String { "Wetter und Flugampel" }
    override var grundstock: Bool { true }
    override func ausgefallen(_ typ: String) -> Bool {
        !WetterWerte.ort.isEmpty
            && Erreichbarkeit.fehlt(typ == "luft" ? "https://air-quality-api.open-meteo.com/" : "https://api.brightsky.dev/")
    }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "wetter", name: "Wetter", breite: 24, hoehe: 10, gruppe: .draussen)
            .mit(.beiAusfall("Ohne Wetterdaten")),
         KachelArt(typ: "regenradar", name: "Regenradar", breite: 8, hoehe: 5, gruppe: .draussen)
            .mit(.beiAusfall("Ohne Wetterdaten")),
         KachelArt(typ: "luft", name: "Luft und Pollen", breite: 6, hoehe: 9, gruppe: .draussen)
            .mit(.beiAusfall("Ohne Wetterdaten"))]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(WetterRahmen(typ: typ, daten: daten)) }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(WetterKachelEinstellungen(typ: typ, daten: daten))
    }

    override func ziel(_ typ: String) -> String? {
        switch typ {
        case "regenradar": "https://www.wetteronline.de/regenradar"
        case "luft": "https://www.wetteronline.de/pollen"
        default: "https://www.wetteronline.de"
        }
    }

    override func takt(_ typen: Set<String>) {
        if !typen.isDisjoint(with: ["wetter", "regenradar", "luft"]) { Wetterdienst.aktuell.pruefen(ortsname: WetterWerte.ort) }
    }

    override func einmalLaden() async { await Wetterdienst.aktuell.laden(ortsname: WetterWerte.ort) }

    override var einstellungenSymbol: String? { "cloud.sun" }
    override var status: String { WetterWerte.ort }
    override func einstellungen() -> AnyView { AnyView(WetterEinstellungen()) }
}

/// Die Kachel mit den globalen Werten; im `body` gelesen, folgt sie jeder Änderung.
private struct WetterRahmen: View {
    var typ: String
    var daten: KachelDaten

    var body: some View {
        Group {
            switch typ {
            case "regenradar": RegenradarKachel(daten: daten)
            case "luft": LuftKachel(daten: daten)
            default: WetterKachel(allgemein: daten.darstellung == "allgemein")
            }
        }
        .environment(\.fluggrenzen, WetterWerte.flug)
        .environment(\.wettertage, WetterWerte.tage)
        .environment(\.drohnenwetter, WetterWerte.drohne)
    }
}

private struct WetterKachelEinstellungen: View {
    var typ: String
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Inhalt") {
            if typ == "wetter" {
                Toggle("Allgemeines Wetter",
                       isOn: Binding { daten.darstellung == "allgemein" } set: { daten.darstellung = $0 ? "allgemein" : nil })
                Text("Zeigt nie Flugampel, Kp-Wert und goldene Stunde. Ort und Vorhersagetage gelten für alle Wetterkacheln.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Gilt für den Ort, der unter „Plugins → Wetter und Flugampel“ eingetragen ist.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct WetterEinstellungen: View {
    var body: some View {
        Section("Wetter") {
            Uebernahmefeld(titel: "Ort", hinweis: "Stadt oder Postleitzahl", wert: WetterWerte.ort) { text in
                let ort = text.trimmingCharacters(in: .whitespaces)
                if !ort.isEmpty { WetterWerte.setzen("ort", ort) }
            }
            Picker("Vorhersage", selection: Binding { WetterWerte.tage } set: { WetterWerte.setzen("tage", String($0)) }) {
                ForEach([3, 5, 7], id: \.self) { Text("\($0) Tage").tag($0) }
            }
            Toggle("Drohnenwetter (Flugampel)",
                   isOn: Binding { WetterWerte.drohne } set: { WetterWerte.setzen("drohne", $0 ? nil : "0") })
            if WetterWerte.drohne {
                DisclosureGroup("Grenzwerte") {
                    ForEach(WetterWerte.grenzen, id: \.name) { g in
                        let wert = Binding { WetterWerte.flug[keyPath: g.pfad] } set: { WetterWerte.setzen(g.name, String($0)) }
                        Stepper("\(g.titel) \(Int(wert.wrappedValue)) \(g.einheit)", value: wert, in: g.bereich, step: 1)
                    }
                    Button("Auf Vorgaben zurücksetzen") {
                        var w = WetterWerte.alle
                        for g in WetterWerte.grenzen { w[g.name] = nil }
                        Wirt.werteSetzen("wetter", w)
                    }
                    Text("Nur ein Wetterhinweis, keine Luftraumprüfung.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

@_cdecl("touchDeckSchnittstelle_WetterPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_WetterPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(WetterErweiterung()).toOpaque()
}
