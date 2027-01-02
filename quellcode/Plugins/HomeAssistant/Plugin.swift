import SwiftUI
import TouchDeckKit

final class HomeAssistantErweiterung: TouchDeckPlugin {
    /// Die Adresse steht in der Konfiguration, die Anmeldung in einer eigenen Datei.
    static var adresse: String { Wirt.werte("homeAssistant")["adresse"] ?? "" }

    private var an = false
    private var ha: HomeAssistant { .aktuell }

    override var kennung: String { "homeAssistant" }
    override var name: String { "Home Assistant" }

    override func ausgefallen(_ typ: String) -> Bool { an && !ha.verbunden && !Self.adresse.isEmpty }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "haWert", name: "Home Assistant", breite: 4, hoehe: 5, titelHinweis: "Name aus Home Assistant")
            .mit(.beiAusfall("Ohne Home Assistant")),
         KachelArt(typ: "haAuto", name: "Auto (Volvo)", breite: 7, hoehe: 8, titelHinweis: "Name des Autos")
            .mit(.beiAusfall("Ohne Home Assistant"))]
    }
    override var freigaben: Set<String> { ["netz"] }
    override var dauerFreigaben: Set<String> { ["netz"] }
    override var netzVerbunden: Bool { ha.verbunden }

    override func eingeschaltet(_ an: Bool) {
        self.an = an
        ha.pruefen(an ? Self.adresse : "")
    }

    /// Verbindet neu, wenn sich die Adresse geändert hat, etwa durch eine Sicherung.
    override func takt(_ typen: Set<String>) { ha.pruefen(an ? Self.adresse : "") }
    override func neuVerbinden() { ha.neuVerbinden() }

    override var hinweis: VerbindungsHinweis? {
        guard an, !ha.verbunden, !Self.adresse.isEmpty else { return nil }
        return VerbindungsHinweis(titel: "Home Assistant nicht verbunden", grund: ha.meldung) { HomeAssistant.aktuell.neuVerbinden() }
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        typ == "haAuto" ? AnyView(HAAutoKachel(daten: daten)) : AnyView(HAKachel(daten: daten))
    }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        typ == "haAuto" ? AnyView(HAAutoWahl(daten: daten)) : AnyView(HAKachelWahl(daten: daten))
    }

    override func ziel(_ typ: String) -> String? { Self.seite(Self.adresse) }

    static func seite(_ adresse: String) -> String? {
        let t = adresse.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        return t.contains("://") ? t : "http://" + t
    }

    override var einstellungenSymbol: String? { "house.fill" }
    override func einstellungen() -> AnyView { AnyView(HAVerbindung(ha: ha)) }
    override var status: String { ha.meldung }

    // MARK: Tasten

    override var tasten: [TastenArt] {
        [TastenArt(typ: "ha", name: "Home Assistant", symbol: "house.fill"),
         TastenArt(typ: "haGruppe", name: "Home Assistant", symbol: "house.fill", familie: "ha"),
         TastenArt(typ: "thermostat", name: "Home Assistant", symbol: "house.fill", familie: "ha")]
    }

    override func tasteFragen(_ typ: String, alt: TasteDaten?, schritt: Bool) -> TasteDaten? { HATasten.fragen(alt: alt) }
    override func tasteBild(_ typ: String, _ daten: TasteDaten) -> TasteBild { HATasten.bild(typ, daten) }
    override func tasteAusfuehren(_ typ: String, _ daten: TasteDaten) async -> Bool { HATasten.ausfuehren(typ, daten) }
    override func tasteKurz(_ typ: String, _ daten: TasteDaten) -> String { HATasten.kurz(typ, daten) }

    override func tasteDruecken(_ typ: String, _ daten: TasteDaten) -> Bool {
        guard typ == "thermostat" else { return false }
        HAThermostat.aktuell.tippen(daten)
        return true
    }

    override func tasteHalten(_ typ: String, _ daten: TasteDaten) -> (@MainActor () -> Void)? {
        guard typ == "thermostat" else { return nil }
        return { HAThermostat.aktuell.stellen(daten, um: nil) }
    }

    override func tasteEinstellungen(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView {
        AnyView(HATastenInhalt(typ: typ, daten: daten))
    }

    override func tasteVerhalten(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView? {
        switch typ {
        case "thermostat": return AnyView(HAThermostatVerhalten(daten: daten))
        case "ha":
            let bereich = HATasten.bereich(daten.wrappedValue.ziel ?? "")
            return HomeAssistant.schaltbar.contains(bereich) || bereich == "climate" ? AnyView(HASchaltVerhalten(daten: daten)) : nil
        default: return nil
        }
    }

    override func tasteZeichen(_ typ: String, _ daten: TasteDaten) -> String? {
        typ == "haGruppe" ? nil : daten.ziel.flatMap { ha.zustaende[$0]?.zeichen }
    }

    override func tasteRueckwaerts(_ typ: String, _ daten: TasteDaten) -> TasteDaten? { Sequenz.rueckwaerts(daten) }
    /// Nicht alles gleichzeitig an Home Assistant schicken.
    override var tasteAbstand: Double { 0.45 }

    override func sequenzPruefung(_ schritte: [(typ: String, daten: TasteDaten)]) -> (@MainActor () async -> Bool)? {
        HATasten.pruefung(Sequenz.soll(schritte.map(\.daten)))
    }
}

struct HAKachelWahl: View {
    @Binding var daten: KachelDaten

    var body: some View {
        let id = daten.werte["entitaet"]
        Section("Inhalt") {
            ZielZeile(titel: "Gerät", wert: id.map { HomeAssistant.aktuell.zustaende[$0]?.name ?? $0 } ?? "wählen") {
                guard let neu = HATasten.waehlen(.alles, "Gerät wählen", vorher: id.map { [$0] } ?? [])?.first else { return }
                var d = daten
                d.werte["entitaet"] = neu
                d.titel = nil
                // Was sich gefahrlos schalten lässt, bekommt gleich den Schalter.
                d.darstellung = HomeAssistant.schaltbar.contains(HATasten.bereich(neu)) ? "schalter" : nil
                daten = d
            }
        }
        Section("Darstellung") {
            Picker("Darstellung", selection: Binding { daten.darstellung ?? "" } set: { daten.darstellung = $0.isEmpty ? nil : $0 }) {
                Text("Automatisch").tag("")
                ForEach(HAAnzeige.Form.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
            Text("Nur „Schalter“ schaltet beim Antippen.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

@_cdecl("touchDeckSchnittstelle_HomeAssistantPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_HomeAssistantPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(HomeAssistantErweiterung()).toOpaque()
}
