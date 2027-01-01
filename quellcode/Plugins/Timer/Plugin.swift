import SwiftUI
import TouchDeckKit

final class TimerErweiterung: TouchDeckPlugin {
    override var kennung: String { "timer" }
    override var name: String { "Timer und Countdown" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "timer", name: "Timer und Stoppuhr", breite: 6, hoehe: 7, gruppe: .alltag),
         KachelArt(typ: "countdown", name: "Countdown", breite: 5, hoehe: 6, gruppe: .alltag, farbe: "cyan")]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        typ == "timer" ? AnyView(TimerKachel(daten: daten)) : AnyView(CountdownKachel(daten: daten))
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        typ == "timer" ? AnyView(TimerEinstellungen(daten: daten)) : AnyView(CountdownEinstellungen(daten: daten))
    }

    override func ziel(_ typ: String) -> String? { typ == "timer" ? "app:com.apple.clock" : "app:com.apple.iCal" }
}

private struct TimerEinstellungen: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Verhalten") {
            Toggle("Pomodoro (25 Minuten Arbeit, 5 Pause)",
                   isOn: Binding { daten.darstellung == "pomodoro" } set: { daten.darstellung = $0 ? "pomodoro" : nil })
            Text("Ohne Pomodoro wählst Du die Zeit auf der Kachel. Das Zeichen oben rechts wechselt zur Stoppuhr.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct CountdownEinstellungen: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Inhalt") {
            DatePicker("Zieltag", selection: Binding {
                Countdown.datum(daten.werte["datum"]) ?? Date()
            } set: { daten.werte["datum"] = Countdown.text($0) }, displayedComponents: .date)
            if daten.werte["datum"] == nil { Button("Heute übernehmen") { daten.werte["datum"] = Countdown.text(Date()) } }
            Toggle("Jedes Jahr (Geburtstag, Jahrestag)",
                   isOn: Binding { daten.darstellung == "jaehrlich" } set: { daten.darstellung = $0 ? "jaehrlich" : nil })
        }
    }
}

@_cdecl("touchDeckSchnittstelle_TimerPlugin")
public func touchDeckSchnittstelle() -> Int32 { 3 }

@MainActor @_cdecl("touchDeck_TimerPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(TimerErweiterung()).toOpaque()
}
