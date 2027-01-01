import SwiftUI
import TouchDeckKit

/// Abschnitte im Bearbeiten-Feld der Kachel. Sie gelten für alle FRITZ!Box-Kacheln, denn es gibt nur eine Verbindung.
struct FritzEinstellungen: View {
    let kanal: Kanal
    @State private var adresse = ""
    @State private var runter = ""
    @State private var rauf = ""
    @State private var nutzer = ""
    @State private var passwort = ""

    var body: some View {
        let box = kanal.lesen(FritzZustand.self) ?? FritzZustand()
        Section("Verbindung") {
            TextField("Adresse", text: $adresse, prompt: Text(FritzAdresse.vorgabe))
            TextField("Tarif Download (Mbit/s)", text: $runter, prompt: Text("laut Leitung"))
            TextField("Tarif Upload (Mbit/s)", text: $rauf, prompt: Text("laut Leitung"))
            LabeledContent("Status", value: box.stand.map { $0.verbunden ? "verbunden" : "getrennt" } ?? (box.meldung.isEmpty ? "–" : box.meldung))
            HStack {
                Spacer()
                Button("Übernehmen") { kanal.senden("einrichten", ["adresse": adresse, "runter": runter, "rauf": rauf]) }
            }
            Text("Die Auslastung bezieht sich auf den Tarif. Ohne Angabe gilt, was die Technik der Leitung hergibt; das ist oft mehr als gebucht. Diese Angaben gelten für alle FRITZ!Box-Kacheln und sofort, auch nach „Verwerfen“.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            (adresse, nutzer) = (box.adresse, box.nutzer)
            (runter, rauf) = (Self.text(box.tarifRunter), Self.text(box.tarifRauf))
        }
        Section("Anmeldung (freiwillig)") {
            TextField("Benutzer", text: $nutzer)
            SecureField("Passwort", text: $passwort)
            LabeledContent("Status", value: box.anmeldung.isEmpty ? (box.angemeldet ? "eingerichtet" : "nicht angemeldet") : box.anmeldung)
            HStack {
                if box.angemeldet { Button("Abmelden") { kanal.senden("abmelden") } }
                Spacer()
                Button("Anmelden") {
                    kanal.senden("anmelden", ["nutzer": nutzer, "passwort": passwort])
                    passwort = ""
                }
                .disabled(nutzer.isEmpty || passwort.isEmpty)
            }
            Text("Nur für die Laufzeit der Box und die Version von FRITZ!OS. Das Passwort liegt unverschlüsselt auf diesem Mac in einer Datei, die nur Dein Benutzerkonto lesen darf, und geht nie im Klartext durchs Netz.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private static func text(_ tarif: Double?) -> String {
        tarif.map { $0.formatted(.number.grouping(.never).locale(Locale(identifier: "de_DE"))) } ?? ""
    }
}
