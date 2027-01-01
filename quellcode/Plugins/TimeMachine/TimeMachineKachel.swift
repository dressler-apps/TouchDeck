import AppKit
import SwiftUI
import TouchDeckKit

/// Time Machine über `tmutil`: Stand je Ziel, Sicherung starten und abbrechen. Alles ohne Administratorrechte.
struct TimeMachineStand: Equatable, Sendable {
    struct Ziel: Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var letzte: Date?
        /// Ergebnis und Zeit des letzten Versuchs; 0 heißt gelungen.
        var ergebnis = 0
        var versuch: Date?

        /// Rot: letzter Versuch gescheitert oder seit `tage` Tagen keine Sicherung (0 schaltet die Frist ab).
        func schlecht(_ jetzt: Date, nach tage: Int) -> Bool {
            fehler != nil || (tage > 0 && letzte.map { jetzt.timeIntervalSince($0) > Double(tage) * 86400 } ?? false)
        }

        var fehler: String? {
            switch ergebnis {
            case 0: nil
            // Im Protokoll nachgesehen: BACKUP_FAILED_DISCONNECTED_SOURCE.
            case 37: "Quell-Laufwerk wurde während der Sicherung getrennt"
            default: "letzte Sicherung fehlgeschlagen (Code \(ergebnis))"
            }
        }
    }

    /// Der jüngste Versuch über alle Ziele ist gescheitert.
    var zuletztGescheitert: Bool {
        !laeuft && ziele.max { ($0.versuch ?? .distantPast) < ($1.versuch ?? .distantPast) }?.fehler != nil
    }

    var ziele: [Ziel] = []
    var laeuft = false
    /// 0…1; `nil`, solange Time Machine noch vorbereitet.
    var anteil: Double?
    /// Ziel der laufenden Sicherung.
    var aktiv: String?

    /// Eines der Ziele wurde länger als `tage` nicht gesichert; 0 schaltet das ab, während einer Sicherung nie.
    func alarm(_ jetzt: Date, nach tage: Int) -> Bool {
        tage > 0 && !laeuft && ziele.contains { z in z.letzte.map { jetzt.timeIntervalSince($0) > Double(tage) * 86400 } ?? false }
    }

    /// Namen aus `tmutil destinationinfo -X`, Zeitpunkte aus com.apple.TimeMachine.plist.
    static func ziele(_ info: [String: Any]?, _ plist: [String: Any]?) -> [Ziel] {
        let gemerkt = plist?["Destinations"] as? [[String: Any]] ?? []
        func letzte(_ z: [String: Any]) -> Date? { (z["SnapshotDates"] as? [Date])?.max() }
        let eingerichtet = info?["Destinations"] as? [[String: Any]] ?? []
        func ziel(_ id: String, _ name: String, _ z: [String: Any]?) -> Ziel {
            Ziel(id: id, name: name, letzte: z.flatMap(letzte), ergebnis: (z?["RESULT"] as? NSNumber)?.intValue ?? 0,
                 versuch: (z?["AttemptDates"] as? [Date])?.max())
        }
        if eingerichtet.isEmpty {
            return gemerkt.map { z in
                ziel(z["DestinationID"] as? String ?? "", z["LastKnownVolumeName"] as? String ?? "Netzlaufwerk", z)
            }
        }
        return eingerichtet.compactMap { e in
            guard let id = e["ID"] as? String else { return nil }
            let z = gemerkt.first { $0["DestinationID"] as? String == id }
            return ziel(id, e["Name"] as? String ?? z?["LastKnownVolumeName"] as? String ?? "Ziel", z)
        }
    }

    /// Ausgabe von `tmutil status`.
    static func lauf(_ text: String) -> (laeuft: Bool, anteil: Double?, ziel: String?) {
        let laeuft = text.contains("Running = 1;")
        let anteil = text.matches(of: /\bPercent = "?([0-9.]+)/).compactMap { Double($0.1) }.first { $0 >= 0 && $0 <= 1 }
        let ziel = text.firstMatch(of: /DestinationID = "([0-9A-F-]+)"/).map { String($0.1) }
        return (laeuft, laeuft ? anteil : nil, laeuft ? ziel : nil)
    }

    private nonisolated static func ausgabe(_ programm: String, _ argumente: [String]) -> Data {
        let p = Process(), rohr = Pipe()
        p.executableURL = URL(fileURLWithPath: programm)
        p.arguments = argumente
        p.standardOutput = rohr
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return Data() }
        let daten = rohr.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return daten
    }

    static func abfragen() async -> TimeMachineStand {
        await Task.detached {
            func plist(_ daten: Data) -> [String: Any]? {
                (try? PropertyListSerialization.propertyList(from: daten, format: nil)) as? [String: Any]
            }
            // Die Datei selbst darf nur lesen, wer Festplattenvollzugriff hat; über `defaults` geht es ohne.
            let gemerkt = plist(ausgabe("/usr/bin/defaults", ["export", "/Library/Preferences/com.apple.TimeMachine", "-"]))
            let info = plist(ausgabe("/usr/bin/tmutil", ["destinationinfo", "-X"]))
            let lauf = lauf(String(decoding: ausgabe("/usr/bin/tmutil", ["status"]), as: UTF8.self))
            return TimeMachineStand(ziele: ziele(info, gemerkt), laeuft: lauf.laeuft, anteil: lauf.anteil, aktiv: lauf.ziel)
        }.value
    }

    @MainActor static func starten(_ ziel: String) async {
        guard !Sperre.aktiv else { return }
        _ = await Task.detached { ausgabe("/usr/bin/tmutil", ["startbackup", "--destination", ziel]) }.value
    }

    @MainActor static func abbrechen() async {
        guard !Sperre.aktiv else { return }
        _ = await Task.detached { ausgabe("/usr/bin/tmutil", ["stopbackup"]) }.value
    }
}

struct TimeMachineKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    @State private var stand: TimeMachineStand?
    /// Gerade gestartet oder abgebrochen: bis der neue Stand da ist.
    @State private var wartet = false

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.6 * u) {
                Ueberschrift(text: daten.titel ?? "Time Machine")
                if let stand {
                    if stand.ziele.isEmpty { Text("nicht eingerichtet").schrift(u, 1.8).foregroundStyle(Theme.gedimmt) }
                    ScrollView {
                        VStack(spacing: 0.4 * u) { ForEach(stand.ziele) { zeile($0, stand) } }
                    }
                    .scrollIndicators(.never)
                    if stand.laeuft { fortschritt(stand) }
                } else {
                    Text("lädt …").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 0.6 * u) {
                    knopf("Durchsuchen", "clock.arrow.circlepath") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Time Machine.app"))
                    }
                    knopf("Einstellungen", "gearshape") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")!)
                    }
                }
            }
        }
        // Der Stand wird regelmäßig neu gelesen; damit wird auch die Frist neu geprüft.
        .overlay { if stand?.zuletztGescheitert == true || stand?.alarm(.now, nach: daten.warnTageWirksam) == true { Blinken() } }
        .task {
            while !Task.isCancelled {
                await lesen()
                try? await Task.sleep(for: .seconds(stand?.laeuft == true || wartet ? 3 : 30))
            }
        }
    }

    private func lesen() async {
        let neu = await TimeMachineStand.abfragen()
        if neu.laeuft != stand?.laeuft { wartet = false }
        stand = neu
    }

    private func zeile(_ z: TimeMachineStand.Ziel, _ stand: TimeMachineStand) -> some View {
        // Älter als drei Tage fällt auf.
        let farbe = z.letzte.map { -$0.timeIntervalSinceNow > 3 * 86400 ? Theme.rot : Theme.gruen } ?? Theme.gedimmt
        let sichert = stand.laeuft && stand.aktiv == z.id
        let rot = !sichert && z.schlecht(.now, nach: daten.warnTageWirksam)
        return HStack(spacing: u) {
            VStack(alignment: .leading, spacing: 0) {
                Text(z.name).schrift(u, 1.7, .bold)
                Text(sichert ? "sichert gerade"
                     : z.letzte.map { "\($0.formatted(.relative(presentation: .named))), \($0.formatted(.dateTime.day().month().hour().minute()))" }
                     ?? "noch keine Sicherung")
                    .schrift(u, 1.4).foregroundStyle(sichert ? Theme.cyan : farbe)
                if !sichert, let fehler = z.fehler {
                    Text(fehler + (z.versuch.map { " · " + $0.formatted(.dateTime.day().month(.twoDigits).hour().minute()) } ?? ""))
                        .schrift(u, 1.3, .bold).foregroundStyle(Theme.rot).lineLimit(2)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if !stand.laeuft {
                Image(systemName: "play.fill").schrift(u, 1.8, .bold).foregroundStyle(Theme.cyan)
                    .frame(width: 4.4 * u, height: 3.8 * u)
                    .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                    .opacity(wartet ? 0.4 : 1)
                    .onTapGesture { starten(z) }
                    .accessibilityLabel("Auf \(z.name) sichern")
            }
        }
        .padding(.horizontal, 0.8 * u).padding(.vertical, 0.3 * u).frame(minHeight: 4.8 * u)
        .background(RoundedRectangle(cornerRadius: u).fill(rot ? Theme.rot.opacity(0.3) : .white.opacity(0.06)))
        .overlay { if rot { RoundedRectangle(cornerRadius: u).strokeBorder(Theme.rot, lineWidth: 0.3 * u) } }
    }

    private func fortschritt(_ stand: TimeMachineStand) -> some View {
        HStack(spacing: u) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(Theme.cyan).frame(width: g.size.width * (stand.anteil ?? 0))
                }
            }
            .frame(height: 1.2 * u)
            Text(stand.anteil.map { "\(Int(($0 * 100).rounded())) %" } ?? "bereitet vor").schrift(u, 1.6, .bold).monospacedDigit()
            Image(systemName: "stop.fill").schrift(u, 1.7, .bold).foregroundStyle(Theme.rot)
                .frame(width: 4.4 * u, height: 3.4 * u)
                .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                .onTapGesture { abbrechen() }
                .accessibilityLabel("Sicherung abbrechen")
        }
        .frame(height: 3.4 * u)
    }

    private func knopf(_ titel: String, _ zeichen: String, _ tun: @escaping () -> Void) -> some View {
        Label(titel, systemImage: zeichen).schrift(u, 1.5, .bold).lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity).frame(height: 3.4 * u)
            .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
            .onTapGesture { if !Sperre.aktiv { tun() } }
    }

    private func starten(_ z: TimeMachineStand.Ziel) {
        guard !wartet, !Sperre.aktiv else { return }
        wartet = true
        Task {
            await TimeMachineStand.starten(z.id)
            await lesen()
        }
    }

    private func abbrechen() {
        Dialog.nachher {
            guard !Sperre.aktiv, Dialog.fragen("Laufende Sicherung abbrechen?", knopf: "Abbrechen der Sicherung", sonst: "Weiter sichern") else { return }
            Task {
                await TimeMachineStand.abbrechen()
                await lesen()
            }
        }
    }
}
