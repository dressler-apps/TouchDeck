import SwiftUI
import TouchDeckKit

/// Anmeldung an Home Assistant: mit Benutzer und Passwort oder mit einem langlebigen Token.
struct HAVerbindung: View {
    var ha: HomeAssistant
    @State private var adresse = ""
    @State private var perToken = false
    @State private var benutzer = ""
    @State private var passwort = ""
    @State private var code = ""
    /// Offene Zwei-Faktor-Abfrage.
    @State private var ablauf: String?
    @State private var token = ""
    @State private var hinweis = ""
    @State private var gespeichert = false
    @State private var laeuft = false

    var body: some View {
        Section("Home Assistant") {
            TextField("Adresse", text: $adresse, prompt: Text("homeassistant.local:8123"))
            Picker("Anmeldung", selection: $perToken) {
                Text("Benutzer").tag(false)
                Text("Token").tag(true)
            }
            .pickerStyle(.segmented)
            if perToken {
                SecureField("Zugriffstoken", text: $token,
                            prompt: Text(gespeichert ? "gespeichert" : "aus dem HA-Profil, Reiter Sicherheit"))
            } else if ablauf != nil {
                TextField("Zwei-Faktor-Code", text: $code).onSubmit(verbinden)
            } else {
                TextField("Benutzername", text: $benutzer)
                SecureField("Passwort", text: $passwort, prompt: Text(gespeichert ? "angemeldet" : "wird nicht gespeichert"))
                    .onSubmit(verbinden)
            }
            LabeledContent("Status", value: hinweis.isEmpty ? ha.meldung : hinweis)
            HStack {
                if gespeichert { Button("Abmelden", action: abmelden) }
                Spacer()
                Button(ablauf == nil ? "Verbinden" : "Code bestätigen", action: verbinden).disabled(laeuft)
            }
        }
        .onAppear {
            adresse = HomeAssistantErweiterung.adresse
            gespeichert = Zugang.token() != nil
        }
    }

    private func verbinden() {
        hinweis = ""
        let ziel = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        guard HomeAssistant.websocket(ziel) != nil else { hinweis = "Adresse fehlt"; return }
        let neu = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if perToken && !neu.isEmpty { return uebernehmen(neu, ziel) }
        // Ohne neue Eingabe nur mit dem Gespeicherten neu verbinden.
        if ablauf == nil && (perToken || passwort.isEmpty) { return uebernehmen(nil, ziel) }
        laeuft = true
        hinweis = "melde an …"
        Task {
            let senden = HAAnmeldung.senden(an: ziel)
            let schritt = if let ablauf {
                await HAAnmeldung.bestaetigen(ablauf: ablauf, code: code.trimmingCharacters(in: .whitespaces), senden)
            } else {
                await HAAnmeldung.anmelden(benutzer: benutzer, passwort: passwort, senden)
            }
            laeuft = false
            hinweis = ""
            switch schritt {
            case let .fertig(erneuern):
                (ablauf, passwort, code) = (nil, "", "")
                uebernehmen(HAAnmeldung.vorsatz + erneuern, ziel)
            case let .code(a):
                (ablauf, passwort, code) = (a, "", "")
            case let .fehler(text):
                // Home Assistant verwirft den Ablauf nach manchen Fehlern; beim Code bleibt er offen.
                if text != "Code falsch" { ablauf = nil }
                hinweis = text
            }
        }
    }

    private func uebernehmen(_ neu: String?, _ ziel: String) {
        if let neu {
            guard Zugang.speichern(neu) else { hinweis = "Anmeldung konnte nicht gespeichert werden"; return }
            gespeichert = true
        }
        token = ""
        Wirt.werteSetzen("homeAssistant", ["adresse": ziel])
        ha.verbinden(ziel, token: Zugang.token())
    }

    private func abmelden() {
        if let alt = Zugang.token() {
            let senden = HAAnmeldung.senden(an: HomeAssistantErweiterung.adresse)
            Task { await HAAnmeldung.widerrufen(alt, senden) }
        }
        // Leere Datei statt keiner: sonst käme ein Token früherer Versionen zurück.
        _ = Zugang.speichern("")
        (gespeichert, ablauf, hinweis) = (false, nil, "")
        ha.verbinden(HomeAssistantErweiterung.adresse, token: nil)
    }
}
