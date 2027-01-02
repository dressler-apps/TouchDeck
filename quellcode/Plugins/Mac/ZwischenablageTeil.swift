import SwiftUI
import TouchDeckKit

final class ZwischenablageErweiterung: TouchDeckPlugin {
    override var kennung: String { "zwischenablage" }
    override var name: String { "Zwischenablage" }
    override var grundstock: Bool { true }
    override var kacheln: [KachelArt] { [KachelArt(typ: "zwischenablage", name: "Zwischenablage", breite: 8, hoehe: 9, gruppe: .mac)
            .mit(.nie("geht immer"))] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(ZwischenablageKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(Section("Inhalt") {
            Text("Antippen kopiert einen Eintrag erneut. Die Liste steht nur im Arbeitsspeicher; Einträge aus Passwortprogrammen, die als vertraulich markiert sind, fehlen.")
                .foregroundStyle(.secondary)
        })
    }
    // Auch auf anderen Seiten mitschreiben.
    override func takt(_ typen: Set<String>) { if typen.contains("zwischenablage") { Zwischenablage.aktuell.pruefen() } }
}
