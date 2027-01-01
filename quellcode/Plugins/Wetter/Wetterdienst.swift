import CoreLocation
import Observation

/// Holt Wetter (Bright Sky/DWD, Sonnenschein gemittelt mit ECMWF von Open-Meteo, alle 15 min)
/// und Kp-Wert (NOAA SWPC, stündlich). Alles ohne Schlüssel.
@MainActor @Observable
final class Wetterdienst {
    static let aktuell = Wetterdienst()

    struct Ort: Hashable, Sendable {
        var name: String
        var breite: Double
        var laenge: Double
    }

    private(set) var ort: Ort?
    private(set) var jetzt: Wetterstunde?
    private(set) var stunden: [Wetterstunde] = []
    private(set) var kp: Double?

    @ObservationIgnored private var naechstesWetter = Date.distantPast
    @ObservationIgnored private var naechsterKp = Date.distantPast
    @ObservationIgnored private var wetterErfolg = Date.distantPast
    @ObservationIgnored private var kpErfolg = Date.distantPast
    @ObservationIgnored private var laeuft = false
    @ObservationIgnored private var ortName = ""
    /// Noch kein Ort eingetragen.
    private(set) var ohneOrt = false

    /// Wird jede Sekunde gerufen; fragt nur ab, wenn es an der Zeit ist.
    func pruefen(ortsname: String) {
        if ohneOrt != ortsname.isEmpty { ohneOrt = ortsname.isEmpty }
        guard !laeuft else { return }
        if ortsname != ortName {
            ortName = ortsname
            (ort, jetzt, stunden, naechstesWetter) = (nil, nil, [], .distantPast)
        }
        guard Date() >= min(naechstesWetter, naechsterKp) else { return }
        laeuft = true
        Task {
            await laden(ortsname: ortsname)
            laeuft = false
        }
    }

    func laden(ortsname: String) async {
        ortName = ortsname
        if Date() >= naechsterKp {
            if let wert = await Self.kpAbrufen() {
                (kp, kpErfolg, naechsterKp) = (wert, Date(), Date() + 3600)
            } else {
                naechsterKp = Date() + 300
                if Date().timeIntervalSince(kpErfolg) > 3 * 3600 { kp = nil }
            }
        }
        guard Date() >= naechstesWetter else { return }
        if ort?.name != ortsname { ort = await Self.suchen(ortsname) }
        if let ort, let w = await Self.wetterAbrufen(ort) {
            (jetzt, stunden, wetterErfolg, naechstesWetter) = (w.jetzt, w.stunden, Date(), Date() + 900)
        } else {
            naechstesWetter = Date() + 60
            // Alte Vorhersagen nicht endlos als aktuell zeigen.
            if Date().timeIntervalSince(wetterErfolg) > 3 * 3600 { (jetzt, stunden) = (nil, []) }
        }
    }

    private static func suchen(_ name: String) async -> Ort? {
        guard !name.isEmpty else { return nil }
        guard let k = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate else { return nil }
        return Ort(name: name, breite: k.latitude, laenge: k.longitude)
    }

    nonisolated static func holen(_ adresse: String) async -> Any? {
        guard let url = URL(string: adresse),
              let (daten, antwort) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
              (antwort as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: daten)
    }

    private nonisolated static func wetterAbrufen(_ ort: Ort) async -> (jetzt: Wetterstunde?, stunden: [Wetterstunde])? {
        let tag = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let lage = String(format: "lat=%.3f&lon=%.3f", ort.breite, ort.laenge)
        let von = Date().formatted(tag), bis = (Date() + 8 * 86400).formatted(tag)
        let basis = "https://api.brightsky.dev"
        guard let vorhersage = await holen("\(basis)/weather?\(lage)&date=\(von)&last_date=\(bis)&tz=\(TimeZone.current.identifier)")
                as? [String: Any], let liste = vorhersage["weather"] as? [[String: Any]] else { return nil }
        let aktuell = await holen("\(basis)/current_weather?\(lage)") as? [String: Any]
        let ecmwf = await holen("https://api.open-meteo.com/v1/forecast?latitude=\(String(format: "%.3f", ort.breite))"
            + "&longitude=\(String(format: "%.3f", ort.laenge))&models=ecmwf_ifs025&hourly=sunshine_duration&forecast_days=9&timeformat=unixtime")
        return ((aktuell?["weather"] as? [String: Any]).flatMap(stunde),
                sonneMitteln(liste.compactMap(stunde), mit: sonnenminuten(ecmwf)))
    }

    /// Sonnenminuten je Stunde aus der Antwort von Open-Meteo.
    nonisolated static func sonnenminuten(_ antwort: Any?) -> [Date: Double] {
        guard let h = (antwort as? [String: Any])?["hourly"] as? [String: Any], let zeiten = h["time"] as? [NSNumber],
              let werte = h["sunshine_duration"] as? [Any] else { return [:] }
        return Dictionary(zip(zeiten, werte).compactMap { zeit, wert in
            (wert as? NSNumber).map { (Date(timeIntervalSince1970: zeit.doubleValue), $0.doubleValue / 60) }
        }, uniquingKeysWith: { a, _ in a })
    }

    /// Mittelwert beider Prognosen; wo eine fehlt, bleibt der DWD-Wert.
    nonisolated static func sonneMitteln(_ stunden: [Wetterstunde], mit zweite: [Date: Double]) -> [Wetterstunde] {
        stunden.map { s in
            guard let a = s.sonne, let b = zweite[s.zeit] else { return s }
            var neu = s
            neu.sonne = (a + b) / 2
            return neu
        }
    }

    nonisolated static func stunde(_ w: [String: Any]) -> Wetterstunde? {
        guard let text = w["timestamp"] as? String, let zeit = ISO8601DateFormatter().date(from: text) else { return nil }
        func zahl(_ namen: String...) -> Double? { namen.lazy.compactMap { (w[$0] as? NSNumber)?.doubleValue }.first }
        return Wetterstunde(zeit: zeit, temperatur: zahl("temperature"), wolken: zahl("cloud_cover"),
                            wind: zahl("wind_speed", "wind_speed_10", "wind_speed_30"),
                            boeen: zahl("wind_gust_speed", "wind_gust_speed_10", "wind_gust_speed_30"),
                            niederschlag: zahl("precipitation"), sonne: zahl("sunshine"), regenrisiko: zahl("precipitation_probability"),
                            symbol: w["icon"] as? String)
    }

    private nonisolated static func kpAbrufen() async -> Double? {
        let liste = await holen("https://services.swpc.noaa.gov/products/noaa-planetary-k-index.json") as? [[String: Any]]
        return (liste?.last?["Kp"] as? NSNumber)?.doubleValue
    }
}
