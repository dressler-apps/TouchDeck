import Foundation

/// Sonnenstand und Mondphase, lokal berechnet (Näherung nach NOAA, auf etwa eine Minute genau).
enum Himmel {
    /// Höhe der Sonne über dem Horizont in Grad.
    static func sonnenhoehe(_ zeit: Date, breite: Double, laenge: Double) -> Double {
        let rad = Double.pi / 180
        let t = (zeit.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525
        let l = (280.46646 + t * (36000.76983 + 0.0003032 * t)).truncatingRemainder(dividingBy: 360)
        let m = (357.52911 + t * 35999.05029) * rad
        let c = sin(m) * (1.914602 - 0.004817 * t) + sin(2 * m) * (0.019993 - 0.000101 * t) + sin(3 * m) * 0.000289
        let omega = (125.04 - 1934.136 * t) * rad
        let lambda = (l + c - 0.00569 - 0.00478 * sin(omega)) * rad
        let schiefe = (23.439291 - 0.0130042 * t + 0.00256 * cos(omega)) * rad
        let deklination = asin(sin(schiefe) * sin(lambda))
        let rektaszension = atan2(cos(schiefe) * sin(lambda), cos(lambda))
        let sternzeit = 280.46061837 + 360.98564736629 * (t * 36525) + laenge
        let stundenwinkel = sternzeit * rad - rektaszension
        let b = breite * rad
        return asin(sin(b) * sin(deklination) + cos(b) * cos(deklination) * cos(stundenwinkel)) / rad
    }

    enum Licht: Equatable {
        case nacht, blau, gold, tag

        init(hoehe: Double) {
            self = hoehe < -6 ? .nacht : hoehe < -4 ? .blau : hoehe < 6 ? .gold : .tag
        }
    }

    struct Tageslauf {
        var beginn: Date
        /// Zusammenhängende Abschnitte in Minuten seit Mitternacht.
        var abschnitte: [(von: Int, bis: Int, licht: Licht)]
        var aufgang: Date?
        var untergang: Date?
        /// Anfänge der goldenen Stunden (morgens, abends).
        var goldeneStunden: [Date]
    }

    static func tageslauf(_ tag: Date, breite: Double, laenge: Double, kalender: Calendar = .current) -> Tageslauf {
        let beginn = kalender.startOfDay(for: tag)
        var lauf = Tageslauf(beginn: beginn, abschnitte: [], goldeneStunden: [])
        var vorher: (hoehe: Double, licht: Licht)?
        for minute in 0..<1440 {
            let zeit = beginn + Double(minute) * 60
            let h = sonnenhoehe(zeit, breite: breite, laenge: laenge)
            let licht = Licht(hoehe: h)
            if let v = vorher {
                // −0,833°: Oberrand der Sonne am Horizont, mit Lichtbrechung.
                if v.hoehe < -0.833 && h >= -0.833 { lauf.aufgang = zeit }
                if v.hoehe >= -0.833 && h < -0.833 { lauf.untergang = zeit }
                if licht == .gold && v.licht != .gold { lauf.goldeneStunden.append(zeit) }
            }
            if vorher?.licht == licht {
                lauf.abschnitte[lauf.abschnitte.count - 1].bis = minute + 1
            } else {
                lauf.abschnitte.append((minute, minute + 1, licht))
            }
            vorher = (h, licht)
        }
        return lauf
    }

    /// Alter des Mondes als Anteil des Zyklus: 0 Neumond, 0,5 Vollmond.
    static func mondphase(_ zeit: Date) -> Double {
        let neumond = 947_182_440.0 // 6.1.2000 18:14 UTC
        let zyklus = 29.530588853 * 86400
        let rest = (zeit.timeIntervalSince1970 - neumond).truncatingRemainder(dividingBy: zyklus) / zyklus
        return rest < 0 ? rest + 1 : rest
    }

    static func mondname(_ phase: Double) -> (symbol: String, name: String) {
        let namen = [("🌑", "Neumond"), ("🌒", "zunehmende Sichel"), ("🌓", "erstes Viertel"), ("🌔", "zunehmender Mond"),
                     ("🌕", "Vollmond"), ("🌖", "abnehmender Mond"), ("🌗", "letztes Viertel"), ("🌘", "abnehmende Sichel")]
        let n = namen[Int((phase * 8).rounded()) % 8]
        return (n.0, n.1)
    }
}
