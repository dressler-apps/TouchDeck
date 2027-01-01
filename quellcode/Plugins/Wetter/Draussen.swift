import SwiftUI
import TouchDeckKit

/// Niederschlag der nächsten zwei Stunden aus dem Radar des DWD.
struct Regenwert: Equatable, Sendable {
    var zeit: Date
    /// mm je Stunde.
    var staerke: Double

    /// Antwort von Bright Sky `/radar` (format=plain): je 5 Minuten ein Raster in 0,01 mm.
    static func lesen(_ antwort: Any?, jetzt: Date) -> [Regenwert]? {
        guard let liste = (antwort as? [String: Any])?["radar"] as? [[String: Any]] else { return nil }
        let zeiten = ISO8601DateFormatter()
        return liste.compactMap { r -> Regenwert? in
            guard let text = r["timestamp"] as? String, let zeit = zeiten.date(from: text), zeit > jetzt - 300, zeit <= jetzt + 7200,
                  let raster = r["precipitation_5"] as? [[NSNumber]] else { return nil }
            return Regenwert(zeit: zeit, staerke: (raster.joined().map(\.doubleValue).max() ?? 0) * 0.12)
        }
        .sorted { $0.zeit < $1.zeit }
    }

    static func abrufen(_ ort: Wetterdienst.Ort) async -> [Regenwert]? {
        let antwort = await Wetterdienst.holen(String(format: "https://api.brightsky.dev/radar?lat=%.3f&lon=%.3f&distance=0&format=plain",
                                                      ort.breite, ort.laenge))
        return lesen(antwort, jetzt: Date())
    }

    static func satz(_ werte: [Regenwert]) -> String {
        guard let erster = werte.first else { return "keine Radardaten" }
        let uhr = Date.FormatStyle.dateTime.hour().minute()
        if erster.staerke > 0 {
            guard let ende = werte.first(where: { $0.staerke == 0 }) else { return "Regen hält an" }
            return "Regen bis \(ende.zeit.formatted(uhr))"
        }
        guard let beginn = werte.first(where: { $0.staerke > 0 }) else { return "2 Stunden trocken" }
        return "Regen ab \(beginn.zeit.formatted(uhr))"
    }
}

struct RegenradarKachel: View {
    @Environment(\.u) private var u
    private let wetter = Wetterdienst.aktuell
    var daten: KachelDaten
    @State private var werte: [Regenwert] = []
    @State private var meldung: String?

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.6 * u) {
                Ueberschrift(text: daten.titel ?? "Regenradar")
                Text(wetter.ohneOrt ? "Ort in den Einstellungen eintragen" : meldung ?? (werte.isEmpty ? "lädt …" : Regenwert.satz(werte)))
                    .schrift(u, 2.4, .bold).lineLimit(1).minimumScaleFactor(0.5)
                Regenbalken(werte: werte)
                HStack {
                    Text("jetzt"); Spacer(); Text("1 h"); Spacer(); Text("2 h")
                }
                .schrift(u, 1.4).foregroundStyle(Theme.gedimmt)
            }
        }
        .task(id: wetter.ort) {
            (werte, meldung) = ([], nil)
            guard let ort = wetter.ort else { return }
            while !Task.isCancelled {
                let neu = await Regenwert.abrufen(ort)
                if let neu { (werte, meldung) = (neu, nil) }
                else if werte.isEmpty || Date().timeIntervalSince(werte[0].zeit) > 1800 { (werte, meldung) = ([], "Radar nicht erreichbar") }
                try? await Task.sleep(for: .seconds(neu == nil ? 60 : 300))
            }
        }
    }
}

/// Ein Balken je fünf Minuten.
struct Regenbalken: View {
    @Environment(\.u) private var u
    var werte: [Regenwert]

    var body: some View {
        GeometryReader { g in
            // 2,5 mm/h ist schon kräftiger Regen; stärkerer dehnt die Skala.
            let hoechst = max(werte.map(\.staerke).max() ?? 0, 2.5)
            HStack(alignment: .bottom, spacing: g.size.width * 0.006) {
                ForEach(werte, id: \.zeit) { w in
                    RoundedRectangle(cornerRadius: 0.3 * u)
                        .fill(w.staerke > 0 ? Theme.blau : .white.opacity(0.12))
                        .frame(height: max(g.size.height * w.staerke / hoechst, 0.4 * u))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
        }
    }
}

/// Luftqualität (europäischer Index) und Pollen aus dem Modell von Copernicus/CAMS über Open-Meteo.
struct Luft: Equatable, Sendable {
    var index: Int?
    var pm25: Double?
    var pm10: Double?
    var ozon: Double?
    var nox: Double?
    var pollen: [Pollen] = []
    /// Pollenwerte gibt es nur für Europa.
    var mitPollen = false

    struct Pollen: Equatable, Sendable {
        var name: String
        /// Körner je m³.
        var menge: Double
    }

    private static let arten = [("grass_pollen", "Gräser"), ("birch_pollen", "Birke"), ("alder_pollen", "Erle"),
                                ("mugwort_pollen", "Beifuß"), ("ragweed_pollen", "Ambrosia"), ("olive_pollen", "Olive")]

    static func lesen(_ antwort: Any?) -> Luft? {
        guard let w = (antwort as? [String: Any])?["current"] as? [String: Any] else { return nil }
        func zahl(_ k: String) -> Double? { (w[k] as? NSNumber)?.doubleValue }
        return Luft(index: zahl("european_aqi").map { Int($0.rounded()) }, pm25: zahl("pm2_5"), pm10: zahl("pm10"),
                    ozon: zahl("ozone"), nox: zahl("nitrogen_dioxide"),
                    pollen: arten.compactMap { k, name in zahl(k).flatMap { $0 >= 1 ? Pollen(name: name, menge: $0) : nil } }
                        .sorted { $0.menge > $1.menge },
                    mitPollen: arten.contains { zahl($0.0) != nil })
    }

    static func stufe(_ index: Int) -> String {
        switch index {
        case ..<20: "gut"
        case ..<40: "ordentlich"
        case ..<60: "mäßig"
        case ..<80: "schlecht"
        case ..<100: "sehr schlecht"
        default: "extrem schlecht"
        }
    }

    /// Grobe Einteilung; die Reizschwelle ist je Mensch verschieden.
    static func pollenstufe(_ menge: Double) -> String { menge < 10 ? "gering" : menge < 50 ? "mittel" : "hoch" }
}

struct LuftKachel: View {
    @Environment(\.u) private var u
    private let wetter = Wetterdienst.aktuell
    var daten: KachelDaten
    @State private var luft: Luft?
    @State private var fehlt = false

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.5 * u) {
                Ueberschrift(text: daten.titel ?? "Luft und Pollen")
                if let luft {
                    let index = luft.index ?? 0
                    let farbe = index < 40 ? Theme.gruen : index < 80 ? Theme.orange : Theme.rot
                    HStack(alignment: .firstTextBaseline, spacing: u) {
                        Text(luft.index.map(String.init) ?? "–").schrift(u, 4.5, .bold).foregroundStyle(farbe)
                        Text(luft.index.map(Luft.stufe) ?? "").schrift(u, 2, .bold)
                    }
                    Text([("PM2,5", luft.pm25), ("PM10", luft.pm10), ("Ozon", luft.ozon), ("NO₂", luft.nox)]
                        .compactMap { name, wert in wert.map { "\(name) \(Int($0.rounded()))" } }.joined(separator: " · "))
                        .schrift(u, 1.4).foregroundStyle(Theme.gedimmt).lineLimit(2)
                    if luft.mitPollen {
                        GeometryReader { g in
                            VStack(alignment: .leading, spacing: 0) {
                                if luft.pollen.isEmpty { Text("Keine Pollen in der Luft").schrift(u, 1.6) }
                                ForEach(luft.pollen.prefix(max(Int(g.size.height / (2.4 * u)), 0)), id: \.name) { p in
                                    HStack {
                                        Text(p.name)
                                        Spacer(minLength: 0)
                                        Text(Luft.pollenstufe(p.menge))
                                            .foregroundStyle(p.menge < 10 ? Theme.gruen : p.menge < 50 ? Theme.orange : Theme.rot)
                                    }
                                    .schrift(u, 1.6).frame(height: 2.4 * u)
                                }
                            }
                        }
                    }
                } else {
                    Text(wetter.ohneOrt ? "Ort in den Einstellungen eintragen" : fehlt ? "nicht erreichbar" : "lädt …")
                        .schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                }
                Spacer(minLength: 0)
            }
        }
        .task(id: wetter.ort) {
            (luft, fehlt) = (nil, false)
            guard let ort = wetter.ort else { return }
            while !Task.isCancelled {
                let felder = "european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide,grass_pollen,birch_pollen,alder_pollen,mugwort_pollen,ragweed_pollen,olive_pollen"
                let neu = Luft.lesen(await Wetterdienst.holen(String(
                    format: "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%.3f&longitude=%.3f&current=", ort.breite, ort.laenge) + felder))
                if let neu { luft = neu }
                fehlt = neu == nil
                try? await Task.sleep(for: .seconds(neu == nil ? 120 : 1800))
            }
        }
    }
}
