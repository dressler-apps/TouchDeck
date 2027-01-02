import Foundation
import TouchDeckKit

/// Der eingebaute Akku eines MacBooks. An einem Mac ohne Akku gibt es keinen Stand und damit auch keine Messwerte.
struct MacAkku: Equatable {
    enum Zustand: String {
        case laedt = "lädt", entlaedt = "entlädt", voll = "voll"
        /// Am Netzteil, ohne zu laden, etwa beim Ladelimit oder „optimierten Laden“.
        case gehalten = "lädt nicht"
    }

    /// 0…100, wie in der Menüleiste.
    var stand: Double
    var zustand: Zustand
    /// Positiv fließt Leistung in den Akku, negativ heraus. Nil, wenn der Akku keine Messung meldet.
    var watt: Double?

    /// Liest die Felder des IOKit-Diensts `AppleSmartBattery`.
    init?(_ felder: [String: Any]) {
        func zahl(_ name: String) -> NSNumber? { felder[name] as? NSNumber }
        guard zahl("BatteryInstalled")?.boolValue != false,
              let jetzt = zahl("CurrentCapacity")?.doubleValue,
              let voll = zahl("MaxCapacity")?.doubleValue, voll > 0 else { return nil }
        stand = min(max(jetzt / voll * 100, 0), 100)

        if zahl("ExternalConnected")?.boolValue != true {
            zustand = .entlaedt
        } else if zahl("FullyCharged")?.boolValue == true {
            zustand = .voll
        } else {
            zustand = zahl("IsCharging")?.boolValue == true ? .laedt : .gehalten
        }

        // Milliampere mal Millivolt. Der Strom ist beim Entladen negativ, steht dort aber als vorzeichenlose
        // 64-Bit-Zahl; `int64Value` stellt das Vorzeichen wieder her.
        if let strom = (zahl("InstantAmperage") ?? zahl("Amperage"))?.int64Value,
           let spannung = zahl("Voltage")?.doubleValue {
            watt = Double(strom) * spannung / 1_000_000
        }
    }

    /// Maximale Kapazität in Prozent und Ladezyklen aus `system_profiler SPPowerDataType -json`.
    /// Die Rohwerte des Akkus weichen um einige Prozent von dem ab, was die Systemeinstellungen zeigen.
    static func gesundheit(_ ausgabe: String) -> (prozent: Double, zyklen: Int?)? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(ausgabe.utf8)) as? [String: Any],
              let bereiche = json["SPPowerDataType"] as? [[String: Any]],
              let info = bereiche.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first,
              let text = info["sppower_battery_health_maximum_capacity"] as? String,
              let prozent = Double(text.prefix { $0.isNumber }) else { return nil }
        return (prozent, (info["sppower_battery_cycle_count"] as? NSNumber)?.intValue)
    }

    /// Die Messwerte für die Kachel, ohne die Gesundheit: Sie kommt aus einer anderen Quelle.
    func groessen() -> [String: Messwerte.Groesse] {
        let de = Locale(identifier: "de_DE")
        let prozent = Int(stand.rounded())
        // Nur ohne Netzteil ist ein niedriger Stand ein Grund zur Warnung.
        let knapp = zustand == .entlaedt
        let standFarbe = knapp && prozent <= 10 ? Theme.rot : knapp && prozent <= 20 ? Theme.orange : Theme.gruen
        var ergebnis = [
            "akku.stand": Messwerte.Groesse(zahl: "\(prozent)", einheit: "%", zweitText: "Akku \(prozent) %",
                                            farbe: standFarbe, roh: stand, skala: 100),
            "akku.zustand": Messwerte.Groesse(zahl: zustand.rawValue, einheit: "", zweitText: "Akku \(zustand.rawValue)",
                                              farbe: knapp ? Theme.orange : Theme.gruen, roh: 0, skala: 1),
        ]
        guard let watt else { return ergebnis }
        for (id, wert, name, farbe) in [("akku.laden", max(watt, 0), "Laden", Theme.gruen),
                                        ("akku.entladen", max(-watt, 0), "Entladen", Theme.pink)] {
            let text = wert.formatted(.number.precision(.fractionLength(1)).locale(de))
            ergebnis[id] = Messwerte.Groesse(zahl: text, einheit: "W", zweitText: "\(name) \(text) W",
                                             farbe: farbe, roh: wert, skala: max(60, wert * 1.15))
        }
        return ergebnis
    }
}
