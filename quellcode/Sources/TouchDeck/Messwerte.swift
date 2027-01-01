import Network
import AppKit
import CoreWLAN
import SwiftUI
import Observation

/// Sammelt jede Sekunde die Systemwerte samt Verlauf. Fehlende Werte fehlen auch hier.
@MainActor @Observable
final class Messwerte {
    /// Ein Wert, wie ihn die Sensor-Kachel zeigt.
    struct Groesse {
        var zahl: String
        var einheit: String
        /// Darstellung als Zweitwert.
        var zweitText: String
        var farbe: Color
        var symbol: String?
        var roh: Double
        /// Oberes Ende der Verlaufskurve.
        var skala: Double
        /// Kleine Zeile unter der großen Zahl, etwa Takt und Verbrauch.
        var zusatz: String?
    }

    struct Laufwerk: Equatable {
        var name: String
        var fuellstand: Double
        var lesen: Double?
        var schreiben: Double?
    }

    /// Alle Messwerte, die eine Kachel zeigen kann.
    nonisolated static let namen = [
        "cpu.last": "CPU-Last", "cpu.temperatur": "CPU-Temperatur", "cpu.programm": "Programm mit höchster Last",
        "gpu.last": "GPU-Last", "gpu.temperatur": "GPU-Temperatur",
        "ram.belegt": "Arbeitsspeicher", "ram.druck": "Speicherdruck", "ram.swap": "Auslagerung (Swap)",
        "mac.leistung": "Stromverbrauch Mac", "mac.luefter": "Lüfter", "mac.laufzeit": "Laufzeit seit dem Start",
        "ssd.temperatur": "SSD-Temperatur", "wlan.signal": "WLAN-Empfang", "netz.ping": "Ping ins Internet",
        "netz.empfang": "Netzwerk Empfang", "netz.senden": "Netzwerk Senden",
    ]

    /// 60 s bei einem Wert je Sekunde.
    nonisolated static let laenge = 60

    private(set) var werte: [String: Groesse] = [:]
    private(set) var verlaeufe: [String: [Double]] = [:]
    private(set) var laufwerke: [String: Laufwerk] = [:]

    let wetter = Wetterdienst()
    let ha = HomeAssistant()
    let sq = SQ()

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let smc = SMC()
    @ObservationIgnored private let gpuTakt = GPUTakt()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var befehlZeit: [String: Date] = [:]
    @ObservationIgnored private var ausgaben: [String: String] = [:]
    @ObservationIgnored private var netz: (stand: [String: (empfangen: UInt64, gesendet: UInt64)], zeit: Date)?
    @ObservationIgnored private var takte: (aktiv: UInt64, gesamt: UInt64)?
    @ObservationIgnored private var transfers: [String: (gelesen: UInt64, geschrieben: UInt64, zeit: Date)] = [:]
    @ObservationIgnored private var fuellstaende: [String: (name: String, anteil: Double)] = [:]
    @ObservationIgnored private var fuellstandZeit = Date.distantPast

    init(store: ConfigStore) {
        self.store = store
    }

    @ObservationIgnored private var wach: NSObjectProtocol?
    @ObservationIgnored private let netzwache = NWPathMonitor()
    @ObservationIgnored private var netzDa = true

    /// Gegen App-Nap und nach Unterbrechungen: die Verbindungen sollen von selbst wiederkommen.
    private func verbindungenHalten() {
        // Gedrosselt käme das Lebenszeichen ans Pult zu spät, es trennt nach rund 6 s.
        wach = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                     reason: "Verbindung zu Mischpult und Home Assistant halten")
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                self?.neuVerbinden()
            }
        }
        netzwache.pathUpdateHandler = { [weak self] pfad in
            let da = pfad.status == .satisfied
            Task { @MainActor in
                guard let self, da != self.netzDa else { return }
                self.netzDa = da
                if da { self.neuVerbinden() }
            }
        }
        netzwache.start(queue: .global(qos: .utility))
    }

    private func neuVerbinden() {
        ha.neuVerbinden()
        sq.neuVerbinden()
    }

    func starten() {
        verbindungenHalten()
        messen()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.messen()
                self?.claudePruefen()
                self?.wetterPruefen()
                self?.haPruefen()
            }
        }
        timer?.tolerance = 0.1
    }

    /// Nur abfragen, wenn eine Claude-Kachel angezeigt wird.
    private func claudePruefen() {
    }

    private func wetterPruefen() {
        if store.config.moeglicheKacheln.contains(where: { [.wetter, .regenradar, .luft].contains($0.typ) }) { wetter.pruefen(ortsname: store.config.wetterOrt) }
        if store.config.moeglicheKacheln.contains(where: { $0.typ == .zwischenablage }) { Zwischenablage.aktuell.pruefen() }
    }

    private func haPruefen() {
        ha.pruefen(store.config.aktiv(.homeAssistant) ? store.config.haAdresse : "")
        sq.pruefen(store.config.aktiv(.sq) ? store.config.sqAdresse : "")
    }

    /// Verlauf als Anteile 0…1, rechtsbündig aufgefüllt, solange noch keine 60 Werte da sind.
    func verlauf(_ id: String) -> [Double] {
        guard let v = verlaeufe[id], let g = werte[id], g.skala > 0 else { return [] }
        return v.map { $0 / g.skala }
    }

    /// Temperatursensoren je Chip-Generation laut Stats; gemittelt wird, was antwortet.
    nonisolated static func sensoren(_ chip: String) -> (cpu: [String], gpu: [String]) {
        let tabelle: [(chip: String, cpu: String, gpu: String)] = [
            ("M1", "Tp09 Tp0T Tp01 Tp05 Tp0D Tp0H Tp0L Tp0P Tp0X Tp0b", "Tg05 Tg0D Tg0L Tg0T"),
            ("M2", "Tp1h Tp1t Tp1p Tp1l Tp01 Tp05 Tp09 Tp0D Tp0X Tp0b Tp0f Tp0j", "Tg0f Tg0j"),
            ("M3", "Te05 Te0L Te0P Te0S Tf04 Tf09 Tf0A Tf0B Tf0D Tf0E Tf44 Tf49 Tf4A Tf4B Tf4D Tf4E",
             "Tf14 Tf18 Tf19 Tf1A Tf24 Tf28 Tf29 Tf2A"),
            ("M4", "Te05 Te0S Te09 Te0H Tp01 Tp05 Tp09 Tp0D Tp0V Tp0Y Tp0b Tp0e",
             "Tg0G Tg0H Tg1U Tg1k Tg0K Tg0L Tg0d Tg0e Tg0j Tg0k"),
            ("M5", "Tp00 Tp04 Tp08 Tp0C Tp0G Tp0K Tp0O Tp0R Tp0U Tp0X Tp0a Tp0d Tp0g Tp0j Tp0m Tp0p Tp0u Tp0y",
             "Tg0U Tg0X Tg0d Tg0g Tg0j Tg1Y Tg1c Tg1g"),
            ("M6", "Te07 Te08 Te09 Te0c Te0h Te0i Tp0j Tp0g Tp09 Tp07 Tp0m Tp0L Tp0I Tp0d Tp0E Tp0G Tp0b Tp05",
             "Tg1e Tg0d Tg0c Tg0b Tg1c Tg1d Tg07 Tg1f Tg09 Tg0a Tg1g Tg1h"),
        ]
        // „Apple M4 Pro“ → „M4“. Unbekannte Chips bekommen alle Schlüssel.
        let art = chip.split(separator: " ").first { $0.hasPrefix("M") }.map(String.init)
        let passend = tabelle.filter { $0.chip == art }
        let zeilen = passend.isEmpty ? tabelle : passend
        func liste(_ text: [String]) -> [String] { Set(text.joined(separator: " ").split(separator: " ").map(String.init)).sorted() }
        return (liste(zeilen.map(\.cpu)), liste(zeilen.map(\.gpu)))
    }

    private static let chipSensoren: (cpu: [String], gpu: [String]) = {
        var laenge = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &laenge, nil, 0)
        var name = [UInt8](repeating: 0, count: max(laenge, 1))
        sysctlbyname("machdep.cpu.brand_string", &name, &laenge, nil, 0)
        return sensoren(String(decoding: name.prefix { $0 != 0 }, as: UTF8.self))
    }()

    func messen() {
        var neu: [String: Groesse] = [:]

        let jetzt = Quellen.cpuTakte()
        if let alt = takte, let jetzt, jetzt.gesamt > alt.gesamt, jetzt.aktiv >= alt.aktiv {
            neu["cpu.last"] = prozent(Double(jetzt.aktiv - alt.aktiv) / Double(jetzt.gesamt - alt.gesamt) * 100,
                                      name: "CPU", farbe: Theme.cyan)
        }
        takte = jetzt
        neu["gpu.last"] = gpu()
        neu["cpu.temperatur"] = temperatur(Self.chipSensoren.cpu)
        neu["gpu.temperatur"] = temperatur(Self.chipSensoren.gpu)

        let gib = 1_073_741_824.0
        let gesamt = Double(ProcessInfo.processInfo.physicalMemory)
        if let belegt = Quellen.ramBelegt() {
            neu["ram.belegt"] = Groesse(zahl: ganz(belegt / gib), einheit: "/ \(ganz(gesamt / gib)) GB",
                                        zweitText: "RAM \(ganz(belegt / gib)) GB", farbe: Theme.orange,
                                        roh: belegt, skala: gesamt)
        }
        // Anteil aus dem freien Speicher, Farbe aus der Druckstufe des Systems (1 normal, 2 Warnung, 4 kritisch).
        if let frei = Quellen.sysctl("kern.memorystatus_level"),
           let stufe = Quellen.sysctl("kern.memorystatus_vm_pressure_level") {
            let druck = Double(100 - frei)
            neu["ram.druck"] = Groesse(zahl: ganz(druck), einheit: "%", zweitText: "Speicherdruck \(ganz(druck)) %",
                                       farbe: stufe >= 4 ? Theme.rot : stufe >= 2 ? Theme.orange : Theme.gruen,
                                       roh: druck, skala: 100)
        }

        if let watt = smc?.wert("PSTR"), watt > 0 {
            let spitze = max(verlaeufe["mac.leistung"]?.max() ?? 0, watt)
            neu["mac.leistung"] = Groesse(zahl: ganz(watt), einheit: "W", zweitText: "\(ganz(watt)) W",
                                          farbe: Theme.pink, roh: watt, skala: max(60, spitze * 1.15))
        }
        if let anzahl = smc?.wert("FNum"), anzahl >= 1 {
            let luefter = (0..<Int(anzahl)).compactMap { i in smc?.wert("F\(i)Ac").map { ($0, smc?.wert("F\(i)Mx")) } }
            if !luefter.isEmpty {
                let drehzahl = luefter.map(\.0).reduce(0, +) / Double(luefter.count)
                neu["mac.luefter"] = Groesse(zahl: ganz(drehzahl), einheit: "U/min",
                                             zweitText: "Lüfter \(ganz(drehzahl)) U/min", farbe: Theme.cyan,
                                             roh: drehzahl, skala: max(luefter.compactMap(\.1).max() ?? 6000, 1))
            }
        }

        netzMessen(&neu)
        weitereMessen(&neu)
        werte = neu
        for (id, g) in neu {
            verlaeufe[id] = Array(((verlaeufe[id] ?? []) + [g.roh]).suffix(Self.laenge))
        }
        for id in verlaeufe.keys where neu[id] == nil { verlaeufe[id] = nil }
        laufwerkeMessen()
    }

    private func gezeigt(_ id: String) -> Bool {
        store.config.moeglicheKacheln.contains { $0.typ == .sensor && ($0.haupt == id || $0.zweit == id) }
    }

    private func weitereMessen(_ neu: inout [String: Groesse]) {
        neu["ssd.temperatur"] = temperatur(["TH0x", "TH0a", "TH0b"])
        var swap = xsw_usage(), groesse = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &groesse, nil, 0) == 0 {
            let gib = Double(swap.xsu_used) / 1_073_741_824
            let text = gib.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE")))
            neu["ram.swap"] = Groesse(zahl: text, einheit: "GB", zweitText: "Swap \(text) GB", farbe: Theme.orange,
                                      roh: gib, skala: max(Double(swap.xsu_total) / 1_073_741_824, 1))
        }
        var start = timeval(), laenge = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &start, &laenge, nil, 0) == 0 {
            let s = Int(Date().timeIntervalSince1970) - start.tv_sec
            let (zahl, einheit) = s >= 86400 ? (s / 86400, s / 86400 == 1 ? "Tag" : "Tage") : (s / 3600, "Std.")
            neu["mac.laufzeit"] = Groesse(zahl: "\(zahl)", einheit: einheit, zweitText: "läuft \(s / 86400) T \(s % 86400 / 3600) h",
                                          farbe: Theme.cyan, roh: 0, skala: 1)
        }
        // 0 heißt: nicht verbunden.
        if let dbm = CWWiFiClient.shared().interface()?.rssiValue(), dbm != 0 {
            neu["wlan.signal"] = Groesse(zahl: "\(dbm)", einheit: "dBm", zweitText: "WLAN \(dbm) dBm",
                                         farbe: dbm > -67 ? Theme.gruen : Theme.orange, roh: Double(100 + dbm), skala: 70)
        }
        if gezeigt("netz.ping") {
            befehl("ping", alle: 10, "/sbin/ping", ["-c", "1", "-t", "2", "1.1.1.1"])
            if let zeile = ausgaben["ping"], let r = zeile.range(of: "time="), let ms = Double(zeile[r.upperBound...].prefix { $0.isNumber || $0 == "." }) {
                neu["netz.ping"] = Groesse(zahl: ganz(ms), einheit: "ms", zweitText: "Ping \(ganz(ms)) ms",
                                           farbe: ms < 50 ? Theme.gruen : Theme.orange, roh: ms, skala: 100)
            }
        }
        if gezeigt("cpu.programm") {
            befehl("top", alle: 5, "/bin/ps", ["-Aceo", "pcpu,comm", "-r"])
            let zeile = ausgaben["top"]?.split(separator: "\n").dropFirst().first?.trimmingCharacters(in: .whitespaces) ?? ""
            let teile = zeile.split(separator: " ", maxSplits: 1)
            if teile.count == 2, let last = Double(teile[0].replacingOccurrences(of: ",", with: ".")) {
                neu["cpu.programm"] = Groesse(zahl: ganz(last), einheit: "% \(teile[1])", zweitText: "\(teile[1]) \(ganz(last)) %",
                                              farbe: Theme.cyan, roh: last, skala: max(100, last))
            }
        }
    }

    /// Führt einen Befehl höchstens alle `alle` Sekunden im Hintergrund aus und merkt sich die Ausgabe.
    private func befehl(_ id: String, alle: TimeInterval, _ programm: String, _ argumente: [String]) {
        guard Date().timeIntervalSince(befehlZeit[id] ?? .distantPast) >= alle else { return }
        befehlZeit[id] = Date()
        Task.detached { [weak self] in
            let p = Process(), aus = Pipe()
            p.executableURL = URL(fileURLWithPath: programm)
            p.arguments = argumente
            p.standardOutput = aus
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let daten = aus.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let text = String(decoding: daten, as: UTF8.self)
            await MainActor.run { self?.ausgaben[id] = text }
        }
    }

    private func netzMessen(_ neu: inout [String: Groesse]) {
        let jetzt = (stand: Quellen.netz(), zeit: Date())
        defer { netz = jetzt }
        guard let alt = netz, !jetzt.stand.isEmpty else { return }
        let dauer = max(jetzt.zeit.timeIntervalSince(alt.zeit), 0.1)
        var empfangen = 0.0, gesendet = 0.0
        for (name, n) in jetzt.stand {
            guard let a = alt.stand[name], n.empfangen >= a.empfangen, n.gesendet >= a.gesendet else { continue }
            empfangen += Double(n.empfangen - a.empfangen) / dauer
            gesendet += Double(n.gesendet - a.gesendet) / dauer
        }
        // Beide Kurven teilen sich den Maßstab, mindestens 1 MB/s.
        let spitze = max(verlaeufe["netz.empfang"]?.max() ?? 0, verlaeufe["netz.senden"]?.max() ?? 0, empfangen, gesendet)
        let skala = max(1_000_000, spitze * 1.15)
        for (id, wert, pfeil, farbe) in [("netz.empfang", empfangen, "▼", Theme.gruen), ("netz.senden", gesendet, "▲", Theme.pink)] {
            let (zahl, einheit) = Self.tempo(wert)
            neu[id] = Groesse(zahl: zahl, einheit: einheit, zweitText: "\(pfeil) \(zahl) \(einheit)", farbe: farbe,
                              roh: wert, skala: skala)
        }
    }

    static func tempo(_ bytesJeSekunde: Double) -> (String, String) {
        let de = Locale(identifier: "de_DE")
        if bytesJeSekunde < 999_500 {
            return (Int((bytesJeSekunde / 1000).rounded()).formatted(.number.locale(de)), "KB/s")
        }
        let mb = bytesJeSekunde / 1_000_000
        return (mb.formatted(.number.precision(.fractionLength(mb < 99.95 ? 1 : 0)).locale(de)), "MB/s")
    }

    private func laufwerkeMessen() {
        let pfade = Set(store.config.moeglicheKacheln.flatMap { $0.laufwerke ?? [] })
        // Füllstand nur alle 60 s, außer ein Laufwerk ist neu dazugekommen.
        let zeit = Date()
        let auffrischen = zeit.timeIntervalSince(fuellstandZeit) >= 60
        if auffrischen { fuellstandZeit = zeit }
        var neu: [String: Laufwerk] = [:]
        for pfad in pfade {
            let transfer = Quellen.transfer(pfad)
            // Abgezogene Laufwerke sofort bemerken, neu eingesteckte sofort lesen.
            if !FileManager.default.fileExists(atPath: pfad) { fuellstaende[pfad] = nil; transfers[pfad] = nil; continue }
            if auffrischen || fuellstaende[pfad] == nil { fuellstaende[pfad] = Quellen.fuellstand(pfad) }
            guard let f = fuellstaende[pfad] else { continue }
            var l = Laufwerk(name: f.name, fuellstand: f.anteil)
            if let t = transfer {
                if let alt = transfers[pfad], t.gelesen >= alt.gelesen, t.geschrieben >= alt.geschrieben {
                    let dauer = max(zeit.timeIntervalSince(alt.zeit), 0.1)
                    l.lesen = Double(t.gelesen - alt.gelesen) / dauer
                    l.schreiben = Double(t.geschrieben - alt.geschrieben) / dauer
                }
                transfers[pfad] = (t.gelesen, t.geschrieben, zeit)
            }
            neu[pfad] = l
        }
        if neu != laufwerke { laufwerke = neu }
    }

    private func temperatur(_ schluessel: [String]) -> Groesse? {
        // Abgeschaltete Kerne melden 0 oder Unsinn.
        let t = schluessel.compactMap { smc?.wert($0) }.filter { $0 > 10 && $0 < 130 }
        guard !t.isEmpty else { return nil }
        let mittel = t.reduce(0, +) / Double(t.count)
        return Groesse(zahl: ganz(mittel), einheit: "°C", zweitText: "\(ganz(mittel)) °C", farbe: Theme.temperatur,
                       symbol: "thermometer.medium", roh: mittel, skala: 110)
    }

    private func prozent(_ wert: Double, name: String, farbe: Color) -> Groesse {
        Groesse(zahl: ganz(wert), einheit: "%", zweitText: "\(name) \(ganz(wert)) %", farbe: farbe, roh: wert, skala: 100)
    }

    /// Groß steht die Last nach Takt: oft beschäftigt, aber gedrosselt, ist keine hohe Last.
    /// Ohne Taktwerte bleibt es bei der Auslastung, wie andere Programme sie zeigen.
    private func gpu() -> Groesse? {
        let roh = Quellen.gpuLast()
        let takt = gpuTakt?.lesen()
        guard let takt else { return roh.map { prozent($0, name: "GPU", farbe: Theme.violett) } }
        var groesse = prozent(takt.last * 100, name: "GPU", farbe: Theme.violett)
        let de = Locale(identifier: "de_DE")
        func eine(_ wert: Double) -> String { wert.formatted(.number.precision(.fractionLength(1)).locale(de)) }
        groesse.zusatz = [roh.map { "\(ganz($0)) %" }, "\(eine(takt.mhz / 1000)) GHz", takt.watt.map { "\(eine($0)) W" }]
            .compactMap { $0 }.joined(separator: " · ")
        return groesse
    }

    private func ganz(_ wert: Double) -> String {
        Int(wert.rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))
    }

    /// MB/s wie im Entwurf.
    static func rate(_ bytesJeSekunde: Double?) -> String {
        guard let b = bytesJeSekunde else { return "–" }
        return "\(Int((b / 1_000_000).rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))) MB/s"
    }
}
