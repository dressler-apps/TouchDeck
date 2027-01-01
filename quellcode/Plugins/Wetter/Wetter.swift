import Foundation

/// Eine Stunde (oder der Augenblick) aus Bright Sky. Fehlende Angaben bleiben leer.
struct Wetterstunde: Equatable, Sendable {
    var zeit: Date
    var temperatur: Double?
    var wolken: Double?
    var wind: Double?
    var boeen: Double?
    var niederschlag: Double?
    /// Sonnenschein in dieser Stunde, in Minuten.
    var sonne: Double?
    var regenrisiko: Double?
    var symbol: String?
}

enum Flug: Int, Comparable, Sendable {
    case ok, bedingt, nein

    static func < (a: Flug, b: Flug) -> Bool { a.rawValue < b.rawValue }

    var text: String {
        switch self {
        case .ok: "Flug ok"
        case .bedingt: "bedingt"
        case .nein: "kein Flug"
        }
    }
}

/// Grenzwerte der Flugampel. Nur ein Wetterhinweis, keine Luftraumprüfung.
struct Fluggrenzen: Codable, Equatable {
    var windGelb = 20.0
    var windRot = 35.0
    var boeenGelb = 30.0
    var boeenRot = 45.0
    var regenGelb = 30.0
    var regenRot = 60.0
    var temperaturRot = -10.0
    var kpGelb = 5.0

    func bewerten(_ s: Wetterstunde) -> Flug {
        let wind = s.wind ?? 0, boeen = s.boeen ?? 0, regen = s.regenrisiko ?? 0
        if wind >= windRot || boeen >= boeenRot || regen >= regenRot || (s.temperatur ?? 0) < temperaturRot { return .nein }
        if wind >= windGelb || boeen >= boeenGelb || regen >= regenGelb { return .bedingt }
        return .ok
    }
}

struct Wettertag: Equatable, Identifiable {
    var datum: Date
    var lage: Wetterlage
    var hoch: Int?
    var tief: Int?
    var regen: Int?
    /// nil, wenn es heute schon dunkel ist.
    var flug: Flug?
    /// Sonnenstunden des ganzen Tages.
    var sonne: Double?
    /// Tagsüber vom schwächsten Wind bis zur stärksten Böe, in km/h.
    var wind: ClosedRange<Int>?
    /// Ab einer Sonnenstunde, auf eine Stelle gerundet, wie angezeigt.
    var sonnig: Bool { ((sonne ?? 0) * 10).rounded() >= 10 }
    /// Umrandet wird nur ein Tag mit Sonne, an dem die Flugampel mindestens „bedingt“ zeigt.
    var umrandet: Bool { sonnig && (flug == .ok || flug == .bedingt) }
    var id: Date { datum }

    private static func windspanne(_ stunden: [Wetterstunde]) -> ClosedRange<Int>? {
        let wind = stunden.compactMap(\.wind)
        guard let von = wind.min(), let bis = (wind + stunden.compactMap(\.boeen)).max() else { return nil }
        return Int(von.rounded())...Int(bis.rounded())
    }

    /// Fasst die Stunden je Tag zusammen. Lage, Regen und Flugampel zählen nur zwischen Sonnenauf- und -untergang;
    /// die Ampel nimmt die schlechteste dieser Stunden, heute nur die noch kommenden.
    static func bilden(aus stunden: [Wetterstunde], jetzt: Date, anzahl: Int, grenzen: Fluggrenzen, kp: Double?,
                       breite: Double, laenge: Double, kalender: Calendar = .current) -> [Wettertag] {
        let jeTag = Dictionary(grouping: stunden) { kalender.startOfDay(for: $0.zeit) }
        let heute = kalender.startOfDay(for: jetzt)
        return jeTag.keys.filter { $0 >= heute }.sorted().prefix(anzahl).map { datum -> Wettertag in
            let alle = jeTag[datum] ?? []
            let hell = alle.filter { Himmel.sonnenhoehe($0.zeit, breite: breite, laenge: laenge) > -0.833 }
            let kommend = datum == heute ? hell.filter { $0.zeit >= jetzt - 3600 } : hell
            let temperaturen = alle.compactMap(\.temperatur)
            let wolken = hell.compactMap(\.wolken)
            let mittel = wolken.isEmpty ? nil : wolken.reduce(0, +) / Double(wolken.count)
            var flug = kommend.map(grenzen.bewerten).max()
            if datum == heute, let kp, kp >= grenzen.kpGelb, flug == .ok { flug = .bedingt }
            let sonne = alle.compactMap(\.sonne).isEmpty ? nil : alle.compactMap(\.sonne).reduce(0, +) / 60
            var tag = Wettertag(datum: datum, lage: Wetterlage(tag: hell.isEmpty ? alle : hell, wolken: mittel),
                             hoch: temperaturen.max().map { Int($0.rounded()) },
                             tief: temperaturen.min().map { Int($0.rounded()) },
                             regen: (hell.isEmpty ? alle : hell).compactMap(\.regenrisiko).max().map { Int($0.rounded()) },
                             flug: flug,
                             sonne: sonne)
            tag.wind = windspanne(hell.isEmpty ? alle : hell)
            if tag.sonnig { tag.lage = tag.lage.mitSonne(wolken: mittel) }
            return tag
        }
    }
}

extension Wetterlage {
    /// Das Symbol eines Tages mit mindestens einer Sonnenstunde.
    func mitSonne(wolken: Double?) -> Wetterlage {
        switch self {
        case .bewoelkt: .heiterBisWolkig
        case .heiterBisWolkig: (wolken ?? 100) < 50 ? .heiter : self
        case .regen: .sonneRegen
        case .schnee: .sonneSchnee
        default: self
        }
    }

    init(tag stunden: [Wetterstunde], wolken: Double?) {
        let menge = stunden.compactMap(\.niederschlag).reduce(0, +)
        let symbole = stunden.compactMap(\.symbol)
        if symbole.contains("thunderstorm") {
            self = .gewitter
        } else if symbole.filter({ $0 == "snow" || $0 == "sleet" }).count >= 2 {
            self = .schnee
        } else if menge >= 1 {
            self = .regen
        } else {
            self = (wolken ?? 100) < 25 ? .sonnig : (wolken ?? 100) < 75 ? .heiterBisWolkig : .bewoelkt
        }
    }

    /// Symbol und Wort zum augenblicklichen Wetter nach der Kennung von Bright Sky.
    static func jetzt(_ symbol: String?) -> (lage: Wetterlage, text: String)? {
        switch symbol {
        case "clear-day": (.sonnig, "klar")
        case "clear-night": (.klarNacht, "klar")
        case "partly-cloudy-day": (.heiterBisWolkig, "heiter bis wolkig")
        case "partly-cloudy-night": (.wolkigNacht, "heiter bis wolkig")
        case "cloudy": (.bewoelkt, "bewölkt")
        case "fog": (.nebel, "Nebel")
        case "wind": (.bewoelkt, "windig")
        case "rain": (.regen, "Regen")
        case "thunderstorm": (.gewitter, "Gewitter")
        case "hail": (.regen, "Hagel")
        case "sleet": (.schnee, "Schneeregen")
        case "snow": (.schnee, "Schnee")
        default: nil
        }
    }
}
