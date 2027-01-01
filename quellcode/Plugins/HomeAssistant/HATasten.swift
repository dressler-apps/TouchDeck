import SwiftUI
import TouchDeckKit

/// Thermostate: Antippen wärmer, Doppeltipp kälter, Halten stellt die feste Temperatur.
@MainActor @Observable
final class HAThermostat {
    static let aktuell = HAThermostat()

    @ObservationIgnored private var zweiterTipp: [String: Task<Void, Never>] = [:]
    /// Zuletzt gesendete Solltemperatur, bis Home Assistant sie meldet.
    private var gesendet: [String: (grad: Double, um: Date)] = [:]
    private var ha: HomeAssistant { .aktuell }

    func tippen(_ taste: TasteDaten) {
        guard let id = taste.ziel else { return }
        let stufe = taste.zahl("stufe") ?? 1
        if let wartend = zweiterTipp.removeValue(forKey: id) {
            wartend.cancel()
            stellen(taste, um: -stufe)
        } else {
            zweiterTipp[id] = Task {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled else { return }
                zweiterTipp[id] = nil
                stellen(taste, um: stufe)
            }
        }
    }

    /// Eingestellte Temperatur, inklusive der gerade gesendeten.
    func soll(_ id: String) -> Double? {
        if let g = gesendet[id], Date().timeIntervalSince(g.um) < 8 { return g.grad }
        return ha.zustaende[id]?.soll
    }

    /// `um == nil`: feste Temperatur. Ohne bekannten Stand wird nichts geschrieben.
    func stellen(_ taste: TasteDaten, um: Double?) {
        guard ha.verbunden, let id = taste.ziel, let z = ha.zustaende[id],
              let basis = um == nil ? (taste.zahl("grad") ?? 21) : soll(id) else { return }
        let grad = Temperatur.naechste(basis, um: um ?? 0, min: z.tief ?? 5, max: z.hoch ?? 30, raster: z.raster ?? 0.5)
        gesendet[id] = (grad, Date())
        ha.rufen("climate", "set_temperature", [id], daten: ["temperature": grad])
    }
}

extension TasteDaten {
    func zahl(_ name: String) -> Double? { werte[name].flatMap(Double.init) }
    var ziele: [String] { (werte["ziele"] ?? "").split(separator: "\n").map(String.init) }
}

/// Aussehen und Ausführen der drei Tastenarten.
@MainActor
enum HATasten {
    private static var ha: HomeAssistant { .aktuell }

    static func bereich(_ id: String) -> String { String(id.prefix { $0 != "." }) }

    static func bild(_ typ: String, _ t: TasteDaten) -> TasteBild {
        let id = t.ziel ?? ""
        switch typ {
        case "haGruppe":
            let zustaende = t.ziele.map { ha.zustaende[$0]?.wert }
            let an = zustaende.filter { $0 == "on" }.count
            let bekannt = zustaende.contains { $0 == "on" || $0 == "off" }
            return TasteBild(symbol: an > 0 ? "lightbulb.2.fill" : "lightbulb.2", farbe: an > 0 ? Theme.gold : Theme.gedimmt, titel: t.titel,
                             wert: !bekannt ? "–" : an == 0 ? "aus" : an == zustaende.count ? "an" : "\(an)/\(zustaende.count)")
        case "thermostat":
            let z = ha.zustaende[id]
            let soll = HAThermostat.aktuell.soll(id)
            let heizt = z?.wert != "off" && (soll ?? 0) > (z?.ist ?? 99) + 0.2
            return TasteBild(symbol: heizt ? "flame.fill" : "thermometer.medium", farbe: heizt ? Theme.orange : Theme.blau, titel: t.titel,
                             wert: z?.wert == "off" ? "aus" : Temperatur.text(soll) + "°", unterzeile: "ist " + Temperatur.text(z?.ist) + "°")
        default:
            switch bereich(id) {
            // Szenen, Skripte und Knöpfe haben keinen Zustand, der etwas aussagt.
            case "scene", "script", "button", "input_button":
                let name = bereich(id) == "scene" ? "sparkles" : bereich(id) == "script" ? "play.rectangle.fill" : "hand.tap.fill"
                return TasteBild(symbol: name, farbe: ha.verbunden ? Theme.cyan : Theme.gedimmt, titel: t.titel)
            default:
                guard let d = ha.zustaende[id].flatMap({ HAAnzeige(id, $0, darstellung: nil) }) else {
                    return TasteBild(symbol: "", farbe: Theme.gedimmt, titel: t.titel, wert: "–",
                                     unterzeile: ha.verbunden ? "nicht verfügbar" : "nicht verbunden")
                }
                let schaltet = HomeAssistant.dienst(id) != nil
                return TasteBild(symbol: d.symbol, farbe: Theme.farbe(d.ton), titel: t.titel, wert: schaltet ? nil : d.text,
                                 hervorgehoben: schaltet && d.an)
            }
        }
    }

    static func ausfuehren(_ typ: String, _ t: TasteDaten) -> Bool {
        if typ == "haGruppe" {
            guard ha.verbunden, !t.ziele.isEmpty else { return false }
            // Ist eines an, geht alles aus, sonst alles an.
            let an = t.ziele.contains { ha.zustaende[$0]?.wert == "on" }
            ha.rufen("homeassistant", an ? "turn_off" : "turn_on", t.ziele)
            return true
        }
        guard typ == "ha", let id = t.ziel else { return true }
        // Dass nichts verbunden ist, steht schon auf der Taste.
        guard ha.verbunden else { return false }
        if let grad = t.zahl("grad") {
            ha.rufen("climate", "set_temperature", [id], daten: ["temperature": grad])
        } else if let befehl = t.werte["befehl"], HomeAssistant.schaltbar.contains(bereich(id)) {
            ha.rufen("homeassistant", befehl == "on" ? "turn_on" : befehl == "off" ? "turn_off" : "toggle", [id])
        } else {
            ha.ausloesen(id)
        }
        return true
    }

    static func kurz(_ typ: String, _ t: TasteDaten) -> String {
        let name = t.titel ?? t.ziel ?? "?"
        switch typ {
        case "haGruppe": return "\(name) umschalten"
        case "thermostat": return "Thermostat \(name)"
        default:
            if let grad = t.zahl("grad") { return "\(name): \(Temperatur.text(grad)) °C" }
            let befehl = t.werte["befehl"]
            return "\(name): \(befehl == "on" ? "an" : befehl == "off" ? "aus" : "umschalten / auslösen")"
        }
    }

    /// Nachsehen, ob wirklich alles geschaltet hat; höchstens zweimal nachschicken.
    static func pruefung(_ soll: [String: Bool]) -> (@MainActor () async -> Bool)? {
        guard !soll.isEmpty else { return nil }
        return {
            for runde in 0...2 {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return false }
                let offen = soll.filter { id, an in ha.zustaende[id].map { $0.wert != (an ? "on" : "off") } ?? false }
                if offen.isEmpty { return true }
                if runde == 2 { break }
                for (id, an) in offen { ha.rufen("homeassistant", an ? "turn_on" : "turn_off", [id]) }
            }
            return false
        }
    }

    // MARK: Auswählen

    static func titel(_ id: String) -> String {
        let raum = ha.verzeichnis.raum(id).flatMap { ha.verzeichnis.raeume[$0]?.name }
        return HAZiele.kurzName(ha.zustaende[id]?.name ?? id, raum: raum)
    }

    /// Geräte, die das gezeigte Layout schon enthält.
    private static var imLayout: Set<String> {
        let layout = Wirt.imLayout()
        var ids = Set(layout.kacheln.compactMap { $0.werte["entitaet"] })
        for t in layout.tasten where ["ha", "thermostat"].contains(t.typ) { if let id = t.ziel { ids.insert(id) } }
        for t in layout.tasten { ids.formUnion(t.ziele) }
        return ids
    }

    /// Die gemeinsame Auswahl; `nil`: abgebrochen.
    static func waehlen(_ verwendung: HAVerwendung, _ titel: String, vorher: [String] = [], mehrfach: Bool = false,
                        auchMehrere: Bool = false) -> [String]? {
        let ha = ha, imLayout = imLayout
        return ZielWahl.waehlen(vorher: vorher, mehrfach: mehrfach,
                                mehrere: auchMehrere ? { HAZiele.ha(ha, .gruppe, titel: titel, imLayout: imLayout) } : nil) {
            HAZiele.ha(ha, verwendung, titel: titel, imLayout: imLayout)
        }
    }

    /// Eine Auswahl für alles: aus Thermostat wird die Thermostat-Taste, aus mehreren Geräten eine Gruppe.
    static func fragen(alt: TasteDaten?) -> TasteDaten? {
        let vorher = alt.map { $0.typ == "haGruppe" ? $0.ziele : $0.ziel.map { [$0] } ?? [] } ?? []
        guard let ids = waehlen(.taste, "Home Assistant wählen", vorher: vorher, mehrfach: alt?.typ == "haGruppe", auchMehrere: true),
              let id = ids.first else { return nil }
        // Ein selbst vergebener Titel bleibt.
        let eigener = alt.flatMap { a in a.titel != a.ziel.map(titel) && a.titel != "Gruppe" ? a.titel : nil }
        if ids.count > 1 {
            return TasteDaten(typ: "haGruppe", titel: eigener ?? "Gruppe", werte: ["ziele": ids.joined(separator: "\n")])
        }
        var neu = TasteDaten(typ: "ha", titel: eigener ?? titel(id), ziel: id)
        if id.hasPrefix("climate.") {
            neu.typ = "thermostat"
            neu.werte = ["grad": alt?.werte["grad"] ?? "21.0", "stufe": alt?.werte["stufe"] ?? "1.0"]
        } else if let befehl = alt?.werte["befehl"] {
            neu.werte["befehl"] = befehl
        }
        return neu
    }
}

struct HATastenInhalt: View {
    @Environment(\.istSchritt) private var schritt
    var typ: String
    @Binding var daten: TasteDaten

    private func name(_ id: String?) -> String { id.map { HomeAssistant.aktuell.zustaende[$0]?.name ?? $0 } ?? "wählen" }

    var body: some View {
        ZielZeile(titel: typ == "haGruppe" ? "Geräte" : "Gerät",
                  wert: typ == "haGruppe" ? "\(daten.ziele.count) gewählt" : name(daten.ziel)) { waehlen() }
        if typ == "haGruppe" {
            ForEach(daten.ziele, id: \.self) { Text(name($0)).foregroundStyle(.secondary) }
        }
    }

    private func waehlen() {
        guard schritt else {
            if let neu = HATasten.fragen(alt: daten) { daten = neu }
            return
        }
        let verwendung: HAVerwendung = daten.werte["grad"] != nil ? .thermostat : daten.werte["befehl"] != nil ? .schalten : .taste
        guard let id = HATasten.waehlen(verwendung, "Gerät wählen", vorher: daten.ziel.map { [$0] } ?? [])?.first else { return }
        var neu = daten
        (neu.ziel, neu.titel) = (id, HATasten.titel(id))
        daten = neu
    }
}

struct HAThermostatVerhalten: View {
    @Binding var daten: TasteDaten

    private func zahl(_ name: String, _ vorgabe: Double) -> Binding<Double> {
        Binding { daten.zahl(name) ?? vorgabe } set: { daten.werte[name] = String($0) }
    }

    var body: some View {
        Stepper("Schrittweite: \(Temperatur.text(daten.zahl("stufe") ?? 1)) °C", value: zahl("stufe", 1), in: 0.5...5, step: 0.5)
        Stepper("Beim Halten: \(Temperatur.text(daten.zahl("grad") ?? 21)) °C", value: zahl("grad", 21), in: 5...30, step: 0.5)
        Text("Antippen wärmer, Doppeltipp kälter.").font(.caption).foregroundStyle(.secondary)
    }
}

struct HASchaltVerhalten: View {
    @Binding var daten: TasteDaten

    var body: some View {
        let befehl = daten.werte["befehl"]
        Picker("Antippen", selection: Binding {
            daten.werte["grad"] != nil ? "grad" : befehl == "on" || befehl == "off" ? befehl! : ""
        } set: { wahl in
            var neu = daten
            neu.werte["befehl"] = wahl == "on" || wahl == "off" ? wahl : nil
            neu.werte["grad"] = wahl == "grad" ? neu.werte["grad"] ?? "21.0" : nil
            daten = neu
        }) {
            if HATasten.bereich(daten.ziel ?? "") == "climate" {
                Text("Nur anzeigen").tag("")
                Text("Temperatur setzen").tag("grad")
            } else {
                Text("Umschalten").tag("")
                Text("Einschalten").tag("on")
                Text("Ausschalten").tag("off")
            }
        }
        if let grad = daten.zahl("grad") {
            Stepper("\(Temperatur.text(grad)) °C", value: Binding { daten.zahl("grad") ?? 21 } set: { daten.werte["grad"] = String($0) },
                    in: 5...30, step: 0.5)
        }
    }
}
