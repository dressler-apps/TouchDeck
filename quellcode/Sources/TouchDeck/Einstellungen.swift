import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Die Ebene „App“ im Panel: alles, was nicht zu einem Layout gehört. Wirkt sofort und gehört nicht zu „Verwerfen“.
/// Eine kurze Übersicht führt auf Unterseiten; neue Module bekommen dort ihre eigene, statt die Liste zu verlängern.
struct AppPanel: View {
    @Environment(LayoutEditor.self) private var editor
    @Environment(Messwerte.self) private var messwerte
    @Environment(ConfigStore.self) private var store
    @State private var autostart = false
    @State var seite = Seite.uebersicht
    /// Das aufgeklappte Plugin auf der Seite „Plugins“.
    @State var offen: String?

    enum Seite: Hashable {
        case uebersicht, bildschirm, allgemein, wetter, bibliothek, sicherung, plugins

        var titel: String {
            switch self {
            case .uebersicht: "Einstellungen"
            case .bildschirm: "Bildschirm"
            case .allgemein: "Allgemein"
            case .wetter: "Wetter"
            case .bibliothek: "Bibliothek und Layouts"
            case .sicherung: "Sicherung"
            case .plugins: "Plugins"
            }
        }

        var zurueck: Seite { .uebersicht }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if seite != .uebersicht {
                Button { seite = seite.zurueck } label: {
                    Label(seite.titel, systemImage: "chevron.left").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .accessibilityLabel("Zurück zu \(seite.zurueck.titel)")
            }
            Form { inhalt }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                // Jede Unterseite beginnt oben.
                .id(seite)
        }
        .onAppear {
            autostart = SMAppService.mainApp.status == .enabled
            // Fehlt eine Freigabe, steht die Anleitung gleich da.
            if TouchEingabe.aktuell.freigabeFehlt && !editor.einrichtung { seite = .bildschirm }
        }
    }

    @ViewBuilder private var inhalt: some View {
        switch seite {
        case .uebersicht: uebersicht
        case .bildschirm: BildschirmWahl(store: store, touch: TouchEingabe.aktuell)
        case .allgemein: allgemein
        case .wetter: wetter
        case .bibliothek: bibliothek
        case .sicherung: sicherung
        case .plugins:
            pluginSchalter
            PluginVerwaltung()
        }
    }

    @ViewBuilder private var uebersicht: some View {
        if editor.einrichtung {
            Section("Willkommen") {
                Text("Wähle den Bildschirm und den Ort. Alles Weitere ist freiwillig und lässt sich unter „Plugins“ einschalten.")
                Button("Einrichtung abschließen") { editor.fertig() }
            }
            BildschirmWahl(store: store, touch: TouchEingabe.aktuell)
            wetter
        }
        Section {
            if !editor.einrichtung {
                zeile(.bildschirm, "display", TouchEingabe.aktuell.freigabeFehlt ? "Freigabe fehlt"
                      : store.config.bildschirm.flatMap { $0.isEmpty ? nil : $0 } ?? "beliebig")
                zeile(.allgemein, "gearshape", "")
                zeile(.wetter, "cloud.sun", store.config.wetterOrt)
            }
            zeile(.plugins, "puzzlepiece.extension", "\(Modul.allCases.filter(store.config.aktiv).count) von \(Modul.allCases.count) an")
        }
        Section {
            zeile(.bibliothek, "books.vertical", "")
            zeile(.sicherung, "externaldrive", "")
        }
        Section("Über") {
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            Button("Lizenzen …") {
                if let datei = Bundle.main.url(forResource: "THIRD-PARTY-LICENSES", withExtension: "txt") {
                    NSWorkspace.shared.open(datei)
                }
            }
        }
    }

    private func zeile(_ ziel: Seite, _ symbol: String, _ stand: String) -> some View {
        Button { seite = ziel } label: {
            HStack {
                Label(ziel.titel, systemImage: symbol)
                Spacer()
                Text(stand).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var allgemein: some View {
        Section {
            Toggle("Beim Anmelden starten", isOn: Binding { autostart } set: { autostartSetzen($0) })
            Toggle("Immer im Vordergrund", isOn: wert(\.immerImVordergrund))
            Picker("An den Bildschirmrand heften", selection: wert(\.angeheftet)) {
                Text("aus").tag(Bildschirmrand?.none)
                ForEach(Bildschirmrand.allCases, id: \.self) { Text($0.name).tag(Bildschirmrand?.some($0)) }
            }
            Text("Nur eine kleine Lasche bleibt sichtbar; mit der Maus darauf fährt das Deck herein. Gilt nicht im Vollbild und bei verdeckter Menüleiste.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Mac-Menüleiste verdecken", isOn: wert(\.ohneMenueleiste))
            Text("Das Fenster füllt den Bildschirm samt Menüleiste und behält seine Titelleiste.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Im Vollbild starten", isOn: wert(\.vollbild))
            Text("Ohne Titel- und Menüleiste. Zurück geht es über das Pfeil-Zeichen oben rechts im Deck, einmalig oder dauerhaft.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Animationen", isOn: wert(\.animationen))
        }
    }

    /// Eine eingeklappte Liste aller Plugins. Das aufgeklappte zeigt darunter seine Einstellungen;
    /// die Liste wird dafür an dieser Stelle geteilt, weil sich Abschnitte nicht schachteln lassen.
    @ViewBuilder private var pluginSchalter: some View {
        let alle = Modul.allCases
        let teilung = alle.firstIndex { $0.rawValue == offen }.map { $0 + 1 } ?? alle.count
        Section {
            ForEach(alle.prefix(teilung)) { pluginZeile($0) }
        }
        if teilung > 0, let modul = alle.prefix(teilung).last, modul.rawValue == offen {
            pluginEinstellungen(modul)
        }
        if teilung < alle.count {
            Section {
                ForEach(alle.dropFirst(teilung)) { pluginZeile($0) }
            }
        }
    }

    private func pluginZeile(_ modul: Modul) -> some View {
        HStack(spacing: 8) {
            Button { offen = offen == modul.rawValue ? nil : modul.rawValue } label: {
                HStack(spacing: 8) {
                    Image(systemName: offen == modul.rawValue ? "chevron.down" : "chevron.right")
                        .foregroundStyle(.secondary).frame(width: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(modul.name)
                        let stand = [Plugins.version(kennung: modul.rawValue).map { "Version " + $0 },
                                     store.config.aktiv(modul) ? pluginStand(modul) : nil]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                        if !stand.isEmpty { Text(stand).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(modul.name + (offen == modul.rawValue ? ", einklappen" : ", ausklappen"))
            Toggle(modul.name, isOn: Binding { store.config.aktiv(modul) } set: { an in
                store.aendern { $0.schalten(modul, an) }
            })
            .labelsHidden()
        }
    }

    private func pluginStand(_ modul: Modul) -> String? {
        switch modul {
        case .homeAssistant: messwerte.ha.meldung
        case .sq: messwerte.sq.meldung
        case .spotify: SpotifyWeb.aktuell.angemeldet ? "angemeldet" : "Tasten"
        default: Plugins[modul.rawValue]?.status
        }
    }

    @ViewBuilder private func pluginEinstellungen(_ modul: Modul) -> some View {
        if !store.config.aktiv(modul) {
            Section { Text("Ausgeschaltet. Zum Einrichten erst einschalten.").foregroundStyle(.secondary) }
        } else {
            switch modul {
            case .homeAssistant: HAVerbindung(store: store, ha: messwerte.ha)
            case .sq: SQVerbindung(store: store, sq: messwerte.sq)
            case .spotify: SpotifyVerbindung(store: store)
            default:
                if let p = Plugins[modul.rawValue], p.einstellungenSymbol != nil {
                    p.einstellungen()
                } else {
                    Section {
                        Text(modul == .drohne ? "Die Grenzwerte stehen unter „Wetter“ → Flugampel."
                             : modul == .teams ? "Keine Einstellungen. Teams-Aktionen wählst Du beim Belegen einer Taste."
                             : "Keine Einstellungen. Die Kacheln stellst Du beim Bearbeiten ein.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var bibliothek: some View {
        Section("Bibliothek") {
            Button("Bibliothek öffnen …") { editor.bibliothekZeigen() }
        }
        let standard = !store.config.layouts.contains { $0.name == "Standard" }
        let pult = store.config.aktiv(.sq) && !store.config.layouts.contains { $0.kacheln.contains { $0.typ == .sqBank } }
        if standard || pult {
            Section("Fertige Layouts") {
                if standard {
                    Button("Standard-Layout hinzufügen") {
                        store.aendern { c in
                            var l = Layout.standardProfil()
                            l.id = UUID().uuidString
                            c.layouts.append(l)
                            c.aktivesLayout = l.id
                        }
                    }
                }
                if pult { Button("Mischpult-Layout hinzufügen") { store.aendern { $0.layouts.append(Raster.mischen()) } } }
            }
        }
    }

    private var sicherung: some View {
        Section {
            Button("Alles in Datei sichern …") { editor.sicherungSchreiben() }
            Button("Sicherung laden …") { editor.sicherungLaden() }
            Text("Zugangsdaten stehen nicht darin. Texttasten stehen im Klartext in der Datei.")
                .font(.caption).foregroundStyle(.secondary)
            Button("config.json im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([store.datei]) }
        }
    }

    private var wetter: some View {
        Section("Wetter") {
            Uebernahmefeld(titel: "Ort", hinweis: "Stadt oder Postleitzahl", wert: store.config.wetterOrt) { text in
                let ort = text.trimmingCharacters(in: .whitespaces)
                if !ort.isEmpty { store.aendern { $0.wetterOrt = ort } }
            }
            Picker("Vorhersage", selection: wert(\.wetterTage)) {
                ForEach([3, 5, 7], id: \.self) { Text("\($0) Tage").tag($0) }
            }
            if store.config.drohnenwetter {
                DisclosureGroup("Flugampel") {
                    grenze("Wind gelb ab", \.windGelb, "km/h", 0...100)
                    grenze("Wind rot ab", \.windRot, "km/h", 0...100)
                    grenze("Böen gelb ab", \.boeenGelb, "km/h", 0...150)
                    grenze("Böen rot ab", \.boeenRot, "km/h", 0...150)
                    grenze("Regenrisiko gelb ab", \.regenGelb, "%", 0...100)
                    grenze("Regenrisiko rot ab", \.regenRot, "%", 0...100)
                    grenze("Rot unter", \.temperaturRot, "°C", -30...10)
                    grenze("Kp gelb ab", \.kpGelb, "", 1...9)
                    Button("Auf Vorgaben zurücksetzen") { store.aendern { $0.flug = Fluggrenzen() } }
                    Text("Nur ein Wetterhinweis, keine Luftraumprüfung.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func wert<W: Sendable>(_ pfad: WritableKeyPath<Config, W> & Sendable) -> Binding<W> {
        Binding { store.config[keyPath: pfad] } set: { neu in store.aendern { $0[keyPath: pfad] = neu } }
    }

    private func grenze(_ titel: String, _ pfad: WritableKeyPath<Fluggrenzen, Double> & Sendable, _ einheit: String,
                        _ bereich: ClosedRange<Double>) -> some View {
        let w = Binding { store.config.flug[keyPath: pfad] } set: { neu in store.aendern { $0.flug[keyPath: pfad] = neu } }
        return Stepper("\(titel) \(Int(w.wrappedValue)) \(einheit)", value: w, in: bereich, step: 1)
    }

    /// Anmeldeobjekt von macOS; steht dort unter „TouchDeck“.
    private func autostartSetzen(_ an: Bool) {
        let dienst = SMAppService.mainApp
        do {
            if an {
                try dienst.register()
                if dienst.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            } else {
                try dienst.unregister()
            }
        } catch {
            Dialog.melden("Autostart ließ sich nicht ändern: \(error.localizedDescription)")
        }
        autostart = dienst.status == .enabled
    }
}

/// Bildschirm für Fenster und Touch.
private struct BildschirmWahl: View {
    var store: ConfigStore
    var touch: TouchEingabe

    var body: some View {
        Section("Bildschirm") {
            let gewaehlt = store.config.bildschirm ?? ""
            let namen = NSScreen.screens.map(\.localizedName)
            Picker("TouchDeck zeigen auf", selection: Binding { gewaehlt } set: { neu in store.aendern { $0.bildschirm = neu } }) {
                Text("beliebig").tag("")
                ForEach(namen + (gewaehlt.isEmpty || namen.contains(gewaehlt) ? [] : [gewaehlt]), id: \.self) { Text($0).tag($0) }
            }
            LabeledContent("Touch", value: touch.hindernis?.text ?? touch.geraetName ?? "kein Touchscreen gefunden")
            Button("Alle Freigaben prüfen …") { Freigaben.aktuell.zeigen() }
            if touch.freigabeFehlt {
                Text("Für die Touch-Bedienung braucht TouchDeck zwei Freigaben. Jeweils „Öffnen“ wählen, TouchDeck einschalten und danach neu starten.")
                    .font(.callout)
                freigabe("1. Eingabeüberwachung", touch.darfLesen, lesen: true)
                freigabe("2. Bedienungshilfen", touch.darfKlicken, lesen: false)
                Button("TouchDeck neu starten") { touch.neuerProgrammstart() }
                Text("Steht der Schalter schon auf „an“ und es geht trotzdem nicht, ist der Eintrag veraltet:")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Freigaben zurücksetzen und neu starten") { touch.freigabenZuruecksetzen() }
            }
        }
    }

    private func freigabe(_ name: String, _ erteilt: Bool, lesen: Bool) -> some View {
        LabeledContent {
            if erteilt { Text("erteilt") } else { Button("Öffnen …") { touch.freigeben(lesen: lesen) } }
        } label: {
            Label(name, systemImage: erteilt ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }
    }
}

/// Anmeldung an Home Assistant: mit Benutzer und Passwort oder mit einem langlebigen Token.
private struct HAVerbindung: View {
    var store: ConfigStore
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
            adresse = store.config.haAdresse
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
        store.aendern { $0.haAdresse = ziel }
        ha.verbinden(ziel, token: Zugang.token())
    }

    private func abmelden() {
        if let alt = Zugang.token() {
            let senden = HAAnmeldung.senden(an: store.config.haAdresse)
            Task { await HAAnmeldung.widerrufen(alt, senden) }
        }
        // Leere Datei statt keiner: sonst käme ein Token früherer Versionen zurück.
        _ = Zugang.speichern("")
        (gespeichert, ablauf, hinweis) = (false, nil, "")
        ha.verbinden(store.config.haAdresse, token: nil)
    }
}

/// Adresse des Mischpults eintragen oder im Netz suchen.
private struct SQVerbindung: View {
    var store: ConfigStore
    var sq: SQ
    @State private var adresse = ""
    @State private var gefunden: [String] = []
    @State private var sucht = false
    @State private var hinweis = ""

    var body: some View {
        Section("SQ-Mischpult") {
            TextField("IP-Adresse", text: $adresse, prompt: Text("192.168.1.50")).onSubmit(verbinden)
            LabeledContent("Status", value: sq.meldung)
            HStack {
                Button(sucht ? "Suche läuft …" : "Im Netz suchen", action: suchen).disabled(sucht)
                Spacer()
                Button("Verbinden", action: verbinden)
            }
            ForEach(gefunden, id: \.self) { ip in
                Button(ip) { adresse = ip; verbinden() }.buttonStyle(.link)
            }
            if !hinweis.isEmpty { Text(hinweis).foregroundStyle(.secondary) }
        }
        .onAppear { adresse = store.config.sqAdresse }
    }

    private func verbinden() {
        store.aendern { $0.sqAdresse = adresse.trimmingCharacters(in: .whitespaces) }
        sq.verbinden(store.config.sqAdresse)
    }

    private func suchen() {
        sucht = true
        gefunden = []
        hinweis = ""
        Task {
            gefunden = await SQ.suchen()
            sucht = false
            if gefunden.isEmpty { hinweis = "Kein Pult gefunden. Ist es eingeschaltet und im selben Netz?" }
        }
    }
}

/// Anmeldung für die Spotify-Kachel. Die Tasten zur Steuerung brauchen sie nicht.
private struct SpotifyVerbindung: View {
    var store: ConfigStore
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
            Uebernahmefeld(titel: "Client-ID", hinweis: "32 Zeichen", wert: store.config.spotifyClientID) { text in
                store.aendern { $0.spotifyClientID = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            LabeledContent("Status", value: !web.meldung.isEmpty ? web.meldung : web.angemeldet ? "angemeldet" : "nicht angemeldet")
            HStack {
                if web.angemeldet { Button("Abmelden") { web.abmelden() } }
                Spacer()
                Button("Anmelden") { web.anmelden(clientID: store.config.spotifyClientID) }
                    .disabled(store.config.spotifyClientID.isEmpty)
            }
        }
    }
}

extension LayoutEditor {
    func sicherungSchreiben() {
        let wahl = NSSavePanel()
        wahl.nameFieldStringValue = "TouchDeck \(Date().formatted(.iso8601.year().month().day())).json"
        wahl.allowedContentTypes = [.json]
        Dialog.vorn(wahl)
        guard wahl.runModal() == .OK, let ziel = wahl.url else { return }
        do { try store.sichern(nach: ziel) } catch { Dialog.melden("Sichern fehlgeschlagen: \(error.localizedDescription)") }
    }

    func sicherungLaden() {
        let wahl = NSOpenPanel()
        wahl.allowedContentTypes = [.json]
        wahl.message = "Ersetzt alle Layouts, Vorlagen und Einstellungen durch die Sicherung."
        Dialog.vorn(wahl)
        guard wahl.runModal() == .OK, let quelle = wahl.url else { return }
        do {
            let kopie = try store.wiederherstellen(aus: quelle)
            fertig()
            Dialog.melden("Sicherung geladen. Der bisherige Stand liegt als \(kopie) daneben.")
        } catch {
            Dialog.melden("Das ist keine lesbare TouchDeck-Sicherung.")
        }
    }
}
