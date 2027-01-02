import AppKit
import Observation
import SwiftUI
import TouchDeckKit

/// Timer und Stoppuhr eines Bausteins. Lebt außerhalb der Ansicht, damit er beim Seitenwechsel weiterläuft.
@MainActor @Observable
final class Zeitnehmer {
    private static var alle: [String: Zeitnehmer] = [:]

    static func fuer(_ id: String) -> Zeitnehmer {
        if let z = alle[id] { return z }
        let z = Zeitnehmer()
        alle[id] = z
        return z
    }

    var stoppuhr = false
    /// Eingestellte Zeit des Timers.
    private(set) var dauer: TimeInterval = 5 * 60
    /// Läuft der Timer, steht hier sein Ende.
    private(set) var ende: Date?
    private(set) var rest: TimeInterval = 5 * 60
    private(set) var klingelt = false
    /// Läuft die Stoppuhr, steht hier ihr (rechnerischer) Start.
    private(set) var seit: Date?
    private(set) var gestoppt: TimeInterval = 0
    /// Pomodoro: gezählte Arbeitsphasen und ob gerade Pause ist.
    private(set) var runden = 0
    private(set) var pause = false
    @ObservationIgnored private var wecker: Task<Void, Never>?

    var laeuft: Bool { stoppuhr ? seit != nil : ende != nil }

    func zeit(_ jetzt: Date) -> TimeInterval {
        if stoppuhr { return seit.map { jetzt.timeIntervalSince($0) } ?? gestoppt }
        return ende.map { max($0.timeIntervalSince(jetzt), 0) } ?? rest
    }

    func stellen(_ sekunden: TimeInterval) {
        wecker?.cancel()
        (ende, klingelt) = (nil, false)
        dauer = min(max(sekunden, 60), 24 * 3600)
        rest = dauer
    }

    func umschalten() {
        if klingelt { return quittieren(pomodoro: false) }
        if stoppuhr {
            if let seit { (gestoppt, self.seit) = (Date().timeIntervalSince(seit), nil) } else { seit = Date() - gestoppt }
        } else if let ende {
            wecker?.cancel()
            (rest, self.ende) = (max(ende.timeIntervalSinceNow, 0), nil)
        } else {
            let neu = Date() + (rest > 0 ? rest : dauer)
            ende = neu
            wecker = Task {
                try? await Task.sleep(for: .seconds(neu.timeIntervalSinceNow))
                guard !Task.isCancelled else { return }
                (ende, rest, klingelt) = (nil, 0, true)
                // Eine halbe Minute läuten, dann nur noch anzeigen.
                for _ in 0..<15 where !Task.isCancelled {
                    NSSound(named: "Glass")?.play()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    func zuruecksetzen() {
        if stoppuhr { (seit, gestoppt) = (nil, 0) } else { stellen(dauer) }
    }

    /// Klingeln beenden; beim Pomodoro steht danach die nächste Phase bereit.
    func quittieren(pomodoro: Bool) {
        wecker?.cancel()
        klingelt = false
        guard pomodoro else { rest = dauer; return }
        if !pause { runden += 1 }
        pause.toggle()
        stellen(TimeInterval(Self.minuten(pause: pause, runden: runden) * 60))
    }

    /// 25 Minuten Arbeit, 5 Pause, nach jeder vierten Runde 15.
    nonisolated static func minuten(pause: Bool, runden: Int) -> Int {
        !pause ? 25 : runden % 4 == 0 ? 15 : 5
    }

    nonisolated static func text(_ sekunden: TimeInterval) -> String {
        let s = Int(sekunden.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct TimerKachel: View {
    @Environment(\.u) private var u
    @Environment(\.bausteinID) private var id
    var daten: KachelDaten

    private var pomodoro: Bool { daten.darstellung == "pomodoro" }

    var body: some View {
        let z = Zeitnehmer.fuer(id)
        Glas(ausrichtung: .center) {
            GeometryReader { g in
                let hoch = g.size.height, breit = g.size.width
                let taste = min(hoch * 0.2, breit * 0.2)
                // In kleinen Kacheln schrumpft die Kopfzeile mit, sonst bleibt vom Titel nichts.
                let k = min(u, hoch / 16)
                VStack(spacing: hoch * 0.04) {
                    HStack(spacing: u) {
                        Ueberschrift(text: daten.titel ?? (z.stoppuhr ? "Stoppuhr" : pomodoro ? (z.pause ? "Pause" : "Pomodoro \(z.runden + 1)") : "Timer"))
                        Spacer(minLength: 0)
                        Image(systemName: z.stoppuhr ? "timer" : "stopwatch").schrift(k, 2.2)
                            .frame(width: 5 * k, height: 3.5 * k).contentShape(Rectangle())
                            .onTapGesture { if !z.laeuft { z.stoppuhr.toggle() } }
                            .accessibilityLabel(z.stoppuhr ? "Zum Timer" : "Zur Stoppuhr")
                    }
                    .environment(\.u, k)
                    anzeige(z, min(hoch * 0.34, breit * 0.26))
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { z.klingelt ? z.quittieren(pomodoro: pomodoro) : z.umschalten() }
                    if !z.stoppuhr && !pomodoro && !z.laeuft && !z.klingelt {
                        HStack(spacing: u * 0.6) {
                            wahl("−1", taste) { z.stellen(z.dauer - 60) }
                            ForEach([5, 10, 25], id: \.self) { m in wahl("\(m)", taste) { z.stellen(TimeInterval(m * 60)) } }
                            wahl("+1", taste) { z.stellen(z.dauer + 60) }
                        }
                    }
                    HStack(spacing: 2 * u) {
                        zeichen(z.klingelt ? "bell.slash.fill" : z.laeuft ? "pause.fill" : "play.fill", taste, Theme.cyan) {
                            z.klingelt ? z.quittieren(pomodoro: pomodoro) : z.umschalten()
                        }
                        zeichen("arrow.counterclockwise", taste, Theme.gedimmt) { z.zuruecksetzen() }
                    }
                }
                .frame(width: breit, height: hoch)
            }
        }
        .onAppear {
            if pomodoro && !z.laeuft && z.runden == 0 { z.stellen(25 * 60) }
        }
    }

    /// Jedes neue Bild ordnet das ganze Fenster neu an: Steht die Uhr, wird nichts gezeichnet,
    /// läuft sie, genau beim Wechsel der Sekunde.
    @ViewBuilder private func anzeige(_ z: Zeitnehmer, _ groesse: CGFloat) -> some View {
        if z.klingelt {
            TimelineView(.periodic(from: .now, by: 0.4)) { t in
                ziffern(z.zeit(t.date), groesse).foregroundStyle(Theme.rot)
                    .opacity(Int(t.date.timeIntervalSinceReferenceDate / 0.4) % 2 == 0 ? 0.3 : 1)
            }
        } else if let bezug = z.ende ?? z.seit {
            // Der Anfang liegt in der Vergangenheit, ganze Sekunden vom Ende oder Start entfernt.
            let zurueck = (bezug.timeIntervalSinceNow.rounded(.up) + 1)
            TimelineView(.periodic(from: bezug - max(zurueck, 0) + 0.005, by: 1)) { t in
                ziffern(z.zeit(t.date), groesse).foregroundStyle(Theme.text)
            }
        } else {
            ziffern(z.zeit(.now), groesse).foregroundStyle(Theme.text)
        }
    }

    private func ziffern(_ sekunden: TimeInterval, _ groesse: CGFloat) -> some View {
        Text(Zeitnehmer.text(sekunden))
            .font(.system(size: groesse, weight: .bold).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.4)
    }

    private func wahl(_ text: String, _ h: CGFloat, _ aktion: @escaping () -> Void) -> some View {
        Text(text).font(.system(size: h * 0.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity).frame(height: h)
            .background(Capsule().fill(.white.opacity(0.1)))
            .contentShape(Capsule())
            .onTapGesture(perform: aktion)
    }

    private func zeichen(_ name: String, _ h: CGFloat, _ farbe: Color, _ aktion: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.system(size: h * 0.55, weight: .bold)).foregroundStyle(farbe)
            .frame(width: h * 2, height: h)
            .background(Capsule().fill(.white.opacity(0.1)))
            .contentShape(Capsule())
            .onTapGesture(perform: aktion)
    }
}

/// Tage bis zu einem Datum, auf Wunsch jedes Jahr neu (Geburtstag).
enum Countdown {
    private static var format: Date.ISO8601FormatStyle { Date.ISO8601FormatStyle(timeZone: .current).year().month().day() }

    static func datum(_ text: String?) -> Date? { text.flatMap { try? format.parse($0) } }
    static func text(_ datum: Date) -> String { datum.formatted(format) }

    static func naechstes(_ ziel: Date, jaehrlich: Bool, heute: Date, kalender k: Calendar = .current) -> Date {
        let anfang = k.startOfDay(for: heute)
        guard jaehrlich, k.startOfDay(for: ziel) < anfang else { return ziel }
        let teile = k.dateComponents([.month, .day], from: ziel)
        return k.nextDate(after: anfang - 1, matching: teile, matchingPolicy: .nextTime) ?? ziel
    }

    static func tage(_ ziel: Date, heute: Date, kalender k: Calendar = .current) -> Int {
        k.dateComponents([.day], from: k.startOfDay(for: heute), to: k.startOfDay(for: ziel)).day ?? 0
    }
}

struct CountdownKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten

    var body: some View {
        Glas(ausrichtung: .center) {
            TimelineView(.everyMinute) { t in
                GeometryReader { g in
                    VStack(spacing: 0.3 * u) {
                        Ueberschrift(text: daten.titel ?? "Countdown")
                        if let ziel = Countdown.datum(daten.werte["datum"]) {
                            let tag = Countdown.naechstes(ziel, jaehrlich: daten.darstellung == "jaehrlich", heute: t.date)
                            let n = Countdown.tage(tag, heute: t.date)
                            Text(n == 0 ? "Heute" : "\(abs(n))")
                                .font(.system(size: min(g.size.height * 0.44, g.size.width * 0.4), weight: .bold))
                                .foregroundStyle(Theme.farbe(daten.farbe))
                            if n != 0 {
                                Text(n > 0 ? (n == 1 ? "Tag noch" : "Tage noch") : (n == -1 ? "Tag her" : "Tage her")).schrift(u, 1.8)
                            }
                            Text(tag, format: .dateTime.day().month().year()).schrift(u, 1.6).foregroundStyle(Theme.gedimmt)
                        } else {
                            Text("Datum beim Bearbeiten wählen").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .frame(width: g.size.width, height: g.size.height)
                }
            }
        }
    }
}
