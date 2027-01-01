import AppKit
import SwiftUI
import TouchDeckKit

/// Anmeldung für die Spotify-Kachel. Die Tasten zur Steuerung brauchen sie nicht.
struct SpotifyVerbindung: View {
    @AppStorage(Spotify.ausblendenSchluessel) private var ausblenden = false

    var body: some View {
        let web = SpotifyWeb.aktuell
        Section("Fenster") {
            Toggle("Spotify beim Anmelden und beim Start von TouchDeck ausblenden", isOn: $ausblenden)
        }
        Section("Einmal einrichten") {
            Text("Nur für die Kachel „Spotify-Bibliothek“, mit Spotify Premium. Lege im Developer Dashboard eine App an (Web API), trage als Redirect URI die Adresse unten ein und kopiere die Client-ID hierher.")
            Button("Developer Dashboard öffnen") { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) }
            LabeledContent("Redirect URI") {
                Button(SpotifyWeb.rueckweg, systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(SpotifyWeb.rueckweg, forType: .string)
                }
                .buttonStyle(.link)
            }
        }
        Section("Anmeldung") {
            Uebernahmefeld(titel: "Client-ID", hinweis: "32 Zeichen", wert: SpotifyWerte.clientID) { text in
                SpotifyWerte.setzen(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            LabeledContent("Status", value: !web.meldung.isEmpty ? web.meldung : web.angemeldet ? "angemeldet" : "nicht angemeldet")
            HStack {
                if web.angemeldet { Button("Abmelden") { web.abmelden() } }
                Spacer()
                Button("Anmelden") { web.anmelden(clientID: SpotifyWerte.clientID) }
                    .disabled(SpotifyWerte.clientID.isEmpty)
            }
        }
    }
}
