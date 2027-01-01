import AppKit
import Observation
import SwiftUI
import TouchDeckKit

/// Zeilen, so viele wie in die Höhe passen.
private struct Zeilen<Element: Identifiable, Zeile: View>: View {
    @Environment(\.u) private var u
    var elemente: [Element]
    var hoehe: CGFloat = 4
    @ViewBuilder var zeile: (Element) -> Zeile

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0.4 * u) {
                ForEach(elemente.prefix(max(Int(g.size.height / ((hoehe + 0.4) * u)), 0))) { e in
                    zeile(e).padding(.horizontal, 0.8 * u).frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: hoehe * u)
                        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(0.06)))
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

// MARK: - Programme mit der größten Last

struct Verbraucher: Identifiable, Equatable, Sendable {
    /// Pfad der App, sonst des Programms.
    var id: String
    var name: String
    var cpu: Double
    /// Bytes.
    var ram: Double

    /// Ausgabe von `ps -Axo pid=,ppid=,pcpu=,rss=,comm=`. Hilfsprozesse in einer App zählen zu ihr; Werkzeuge,
    /// die eine App gestartet hat, nennen sie in Klammern, etwa „ditto (DTBackupManager)“.
    static func lesen(_ ausgabe: String) -> [Verbraucher] {
        struct Prozess { var eltern: Int, cpu: Double, kb: Double, pfad: String }
        var alle: [Int: Prozess] = [:]
        for zeile in ausgabe.split(separator: "\n") {
            let teile = zeile.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard teile.count == 5, let pid = Int(teile[0]), let eltern = Int(teile[1]),
                  let cpu = Double(teile[2].replacingOccurrences(of: ",", with: ".")), let kb = Double(teile[3]) else { continue }
            alle[pid] = Prozess(eltern: eltern, cpu: cpu, kb: kb, pfad: String(teile[4]))
        }
        func app(_ pfad: String) -> String? { pfad.range(of: ".app/").map { String(pfad[..<$0.lowerBound]) + ".app" } }
        func kurz(_ pfad: String) -> String {
            let name = (pfad as NSString).lastPathComponent as NSString
            return pfad.hasSuffix(".app") ? name.deletingPathExtension : name as String
        }
        /// Die nächste App in der Kette der Eltern.
        func starter(_ p: Prozess) -> String? {
            var pid = p.eltern
            for _ in 0..<12 {
                guard pid > 1, let e = alle[pid] else { return nil }
                if let a = app(e.pfad) { return a }
                pid = e.eltern
            }
            return nil
        }
        var summe: [String: Verbraucher] = [:]
        for p in alle.values {
            let eigene = app(p.pfad)
            let von = eigene == nil ? starter(p) : nil
            let id = eigene ?? p.pfad + (von.map { " · " + $0 } ?? "")
            var v = summe[id] ?? Verbraucher(id: id, name: kurz(eigene ?? p.pfad) + (von.map { " (\(kurz($0)))" } ?? ""), cpu: 0, ram: 0)
            v.cpu += p.cpu
            v.ram += p.kb * 1024
            summe[id] = v
        }
        return Array(summe.values)
    }

    static func abfragen() async -> [Verbraucher] {
        await Task.detached {
            let p = Process(), rohr = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/ps")
            p.arguments = ["-Axo", "pid=,ppid=,pcpu=,rss=,comm="]
            p.environment = ["LC_ALL": "C.UTF-8"]
            p.standardOutput = rohr
            guard (try? p.run()) != nil else { return [] }
            let daten = rohr.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return lesen(String(decoding: daten, as: UTF8.self))
        }.value
    }
}

struct ProgrammeKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    @State private var liste: [Verbraucher] = []
    @State private var nachRAM = false

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.6 * u) {
                HStack {
                    Ueberschrift(text: daten.titel ?? "Programme")
                    Spacer(minLength: 0)
                    ForEach([false, true], id: \.self) { ram in
                        Text(ram ? "RAM" : "CPU").schrift(u, 1.6, .bold)
                            .foregroundStyle(nachRAM == ram ? Theme.cyan : Theme.gedimmt)
                            .frame(width: 6 * u, height: 3 * u).contentShape(Rectangle())
                            .onTapGesture { nachRAM = ram }
                    }
                }
                Zeilen(elemente: liste.sorted { nachRAM ? $0.ram > $1.ram : $0.cpu > $1.cpu }) { v in
                    HStack(spacing: u) {
                        Text(v.name).schrift(u, 1.7).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(nachRAM ? (v.ram / 1_073_741_824).formatted(.number.precision(.fractionLength(1))) + " GB"
                             : "\(Int(v.cpu.rounded())) %")
                            .schrift(u, 1.7, .bold).monospacedDigit()
                    }
                    .onLongPressGesture(minimumDuration: 0.8) { Dialog.nachher { Self.beenden(v) } }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                liste = await Verbraucher.abfragen()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// Nur Apps, und nur auf dem höflichen Weg: Sie können noch nach dem Sichern fragen.
    private static func beenden(_ v: Verbraucher) {
        guard !Sperre.aktiv else { return }
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.path == v.id && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
        guard !apps.isEmpty else { return Dialog.melden("„\(v.name)“ lässt sich von hier nicht beenden.") }
        guard Dialog.fragen("„\(v.name)“ beenden?", knopf: "Beenden") else { return }
        apps.forEach { $0.terminate() }
    }
}
