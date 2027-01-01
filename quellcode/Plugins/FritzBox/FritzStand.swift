import Foundation

/// Stand der Internetverbindung, wie ihn die FRITZ!Box ohne Anmeldung nennt.
struct FritzStand: Equatable, Codable, Sendable {
    var verbunden: Bool
    /// Hat die Leitung selbst ein Signal? Sonst liegt es nicht am Anbieterzugang.
    var leitungAktiv: Bool
    /// Sekunden seit dem Verbinden.
    var dauer: Int?
    /// Raten in Bit je Sekunde.
    var runter: Double
    var rauf: Double
    /// Was die Technik der Leitung hergibt, in Bit je Sekunde. Der gebuchte Tarif kann kleiner sein.
    var leitungRunter: Double?
    var leitungRauf: Double?
    /// Zähler der Box in Bytes; über welchen Zeitraum sie zählt, sagt sie nicht.
    var empfangen: Double?
    var gesendet: Double?
    var art: String?

    /// Setzt die drei Antworten zusammen; `nil`, wenn Wesentliches fehlt.
    static func lesen(raten: [String: String], leitung: [String: String], verbindung: [String: String]) -> FritzStand? {
        func zahl(_ name: String) -> Double? { raten[name].flatMap(Double.init) }
        guard let status = verbindung["NewConnectionStatus"],
              let runter = zahl("NewByteReceiveRate"), let rauf = zahl("NewByteSendRate") else { return nil }
        let verbunden = status == "Connected"
        return FritzStand(
            verbunden: verbunden, leitungAktiv: leitung["NewPhysicalLinkStatus"] != "Down",
            dauer: verbunden ? verbindung["NewUptime"].flatMap(Int.init) : nil,
            runter: runter * 8, rauf: rauf * 8,
            leitungRunter: zahl("NewX_AVM_DE_Layer1DownstreamMaxBitRate64") ?? leitung["NewLayer1DownstreamMaxBitRate"].flatMap(Double.init),
            leitungRauf: zahl("NewX_AVM_DE_Layer1UpstreamMaxBitRate64") ?? leitung["NewLayer1UpstreamMaxBitRate"].flatMap(Double.init),
            // Die alten Zähler laufen nach 4 GB über, deshalb zählen nur die mit 64 Bit.
            empfangen: zahl("NewX_AVM_DE_TotalBytesReceived64"), gesendet: zahl("NewX_AVM_DE_TotalBytesSent64"),
            art: artName(raten["NewX_AVM_DE_WANAccessType"]))
    }

    private static func artName(_ art: String?) -> String? {
        switch art {
        case "Fiber": "Glasfaser"
        case "DSL": "DSL"
        case "Cable", "X_AVM-DE_Cable": "Kabel"
        case "Ethernet": "LAN"
        case "Mobile", "X_AVM-DE_Mobile": "Mobilfunk"
        default: nil
        }
    }
}

/// Angaben zur Box selbst; dafür ist eine Anmeldung nötig.
struct FritzGeraet: Equatable, Codable, Sendable {
    /// Sekunden seit dem Start der Box.
    var laufzeit: Int
    var version: String

    static func lesen(_ w: [String: String]) -> FritzGeraet? {
        guard let laufzeit = w["NewUpTime"].flatMap(Int.init) else { return nil }
        // „279.08.55“: Die erste Zahl steht für das Modell, der Rest ist die Fassung von FRITZ!OS.
        let teile = (w["NewSoftwareVersion"] ?? "").split(separator: ".").suffix(2)
        let version = teile.enumerated().map { i, t in i == 0 ? String(Int(t) ?? 0) : String(t) }.joined(separator: ".")
        return FritzGeraet(laufzeit: laufzeit, version: version)
    }
}

/// Alles, was Kachel und Einstellungen vom Dienst sehen. Das Passwort gehört nicht dazu.
struct FritzZustand: Equatable, Codable, Sendable {
    struct Punkt: Equatable, Codable, Sendable {
        var runter: Double
        var rauf: Double
    }

    var stand: FritzStand?
    var geraet: FritzGeraet?
    /// Die letzten Minuten, ältester Punkt zuerst.
    var verlauf: [Punkt] = []
    /// Warum es keinen Stand gibt.
    var meldung = ""
    var anmeldung = ""
    var angemeldet = false
    var adresse = FritzAdresse.vorgabe
    var nutzer = ""
    /// Gebuchter Tarif in Mbit/s.
    var tarifRunter: Double?
    var tarifRauf: Double?
}

/// Zahlen so, wie sie auf der Kachel stehen.
enum FritzText {
    /// 0…1; ohne Tarif zählt, was die Leitung hergibt.
    static func auslastung(_ rate: Double, tarif: Double?, leitung: Double?) -> Double? {
        guard let grenze = tarif.map({ $0 * 1e6 }) ?? leitung, grenze > 0 else { return nil }
        return min(max(rate / grenze, 0), 1)
    }

    static func rate(_ bit: Double) -> String {
        let mbit = bit / 1e6
        return zahl(mbit, stellen: mbit < 100 ? 1 : 0)
    }

    static func menge(_ bytes: Double) -> String {
        bytes >= 1e12 ? zahl(bytes / 1e12, stellen: 2) + " TB" : zahl(bytes / 1e9, stellen: bytes < 1e10 ? 1 : 0) + " GB"
    }

    static func dauer(_ sekunden: Int) -> String {
        let (tage, stunden, minuten) = (sekunden / 86400, sekunden / 3600 % 24, sekunden / 60 % 60)
        if tage > 0 { return "\(tage) T \(stunden) Std" }
        return stunden > 0 ? "\(stunden) Std \(minuten) Min" : "\(minuten) Min"
    }

    /// „Glasfaser · FRITZ!OS 8.55“; was fehlt, entfällt.
    static func anschluss(art: String?, version: String?) -> String {
        [art, version.flatMap { $0.isEmpty ? nil : "FRITZ!OS " + $0 }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Eingabe aus den Einstellungen, mit Komma oder Punkt; leer oder unsinnig heißt „kein Tarif“.
    static func tarif(_ text: String) -> Double? {
        guard let wert = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              wert.isFinite, wert > 0 else { return nil }
        return wert
    }

    private static func zahl(_ wert: Double, stellen: Int) -> String {
        wert.formatted(.number.precision(.fractionLength(stellen)).locale(Locale(identifier: "de_DE")))
    }
}
