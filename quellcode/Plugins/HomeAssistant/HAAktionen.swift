import Foundation
import TouchDeckKit

/// Regeln für Sequenzen, Gruppen und Thermostate, wie im Stream-Deck-Plugin „Home Control“.
enum Sequenz {
    /// Rückwärts wird „an“ zu „aus“, Umschalten bleibt; „aus“ und Temperaturen entfallen.
    static func rueckwaerts(_ s: TasteDaten) -> TasteDaten? {
        guard s.typ == "ha", s.werte["grad"] == nil, s.werte["befehl"] != "off" else { return nil }
        var neu = s
        if s.werte["befehl"] == "on" { neu.werte["befehl"] = "off" }
        return neu
    }

    /// Was nach dem Ablauf an oder aus sein soll; umgeschaltete Geräte lassen sich nicht prüfen.
    static func soll(_ schritte: [TasteDaten]) -> [String: Bool] {
        var soll: [String: Bool] = [:], unklar: Set<String> = []
        for s in schritte where s.typ == "ha" && s.werte["grad"] == nil {
            guard let id = s.ziel, HomeAssistant.schaltbar.contains(String(id.prefix { $0 != "." })) else { continue }
            let befehl = s.werte["befehl"]
            if befehl == "on" || befehl == "off" { soll[id] = befehl == "on" } else { unklar.insert(id) }
        }
        for id in unklar { soll[id] = nil }
        return soll
    }
}

enum Temperatur {
    /// Auf die Schrittweite des Thermostats gerundet und in seinen Grenzen.
    static func naechste(_ basis: Double, um delta: Double, min tief: Double, max hoch: Double, raster: Double) -> Double {
        let r = raster > 0 ? raster : 0.5
        return Swift.min(hoch, Swift.max(tief, ((basis + delta) / r).rounded() * r))
    }

    static func text(_ grad: Double?) -> String {
        grad.map { $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) } ?? "–"
    }
}

