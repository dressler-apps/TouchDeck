import SwiftUI
import TouchDeckKit

final class KalenderErweiterung: TouchDeckPlugin {
    override var kennung: String { "kalender" }
    override var name: String { "Kalender und Termine" }
    override var grundstock: Bool { true }
    override var freigaben: Set<String> { ["kalender"] }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "kalender", name: "Kalender mit Wochen", breite: 7, hoehe: 9, gruppe: .alltag)
            .mit(.nie("geht immer")),
         KachelArt(typ: "termin", name: "Termine", breite: 9, hoehe: 8, gewicht: 1.7, gruppe: .alltag)
            .mit(.nie("geht immer"))]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        typ == "termin" ? AnyView(TerminKachel(daten: daten)) : AnyView(KalenderKachel(daten: daten))
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(KalenderWahl(daten: daten))
    }

    override func ziel(_ typ: String) -> String? { "app:com.apple.iCal" }
}

private struct KalenderWahl: View {
    @Binding var daten: KachelDaten

    var body: some View {
        let quelle = Kalender.aktuell
        Section("Inhalt") {
            if quelle.zugriff != .erlaubt {
                Text("TouchDeck braucht die Berechtigung unter Systemeinstellungen → Datenschutz & Sicherheit → Kalender.")
            }
            ForEach(quelle.kalender) { k in
                Toggle(isOn: Binding {
                    Kalender.wahl(daten)?.contains(k.id) ?? true
                } set: { an in
                    var ids = Kalender.wahl(daten) ?? quelle.kalender.map(\.id)
                    if an { ids.append(k.id) } else { ids.removeAll { $0 == k.id } }
                    daten.werte["kalender"] = ids.joined(separator: "\n")
                }) {
                    HStack {
                        Circle().fill(k.farbe).frame(width: 10, height: 10)
                        VStack(alignment: .leading) {
                            Text(k.name)
                            Text(k.konto).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .onAppear { quelle.starten() }
    }
}

@_cdecl("touchDeckSchnittstelle_KalenderPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_KalenderPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(KalenderErweiterung()).toOpaque()
}
