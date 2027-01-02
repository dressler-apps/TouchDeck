import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Die Ebene „App“ im Panel: alles, was nicht zu einem Layout gehört. Wirkt sofort und gehört nicht zu „Verwerfen“.
/// Eine kurze Übersicht führt auf Unterseiten; neue Module bekommen dort ihre eigene, statt die Liste zu verlängern.
struct AppPanel: View {
    @Environment(LayoutEditor.self) private var editor
    @Environment(Verbindungen.self) private var verbindungen
    @Environment(ConfigStore.self) private var store
    @State private var autostart = false
    @State var seite = Seite.uebersicht
    /// Das aufgeklappte Plugin auf der Seite „Plugins“.
    @State var offen: String?

    enum Seite: Hashable {
        case uebersicht, bildschirm, allgemein, bibliothek, sicherung, plugins

        var titel: String {
            switch self {
            case .uebersicht: "Einstellungen"
            case .bildschirm: "Bildschirm"
            case .allgemein: "Allgemein"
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
            Plugins["wetter"]?.einstellungen()
        }
        Section {
            if !editor.einrichtung {
                zeile(.bildschirm, "display", TouchEingabe.aktuell.freigabeFehlt ? "Berechtigung fehlt"
                      : store.config.bildschirm.flatMap { $0.isEmpty ? nil : $0 } ?? "beliebig")
                zeile(.allgemein, "gearshape", "")
                berechtigungen
            }
            zeile(.plugins, "puzzlepiece.extension", "\(PluginEintrag.alle.filter(aktiv).count) von \(PluginEintrag.alle.count) an")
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

    /// Öffnet das eigene Fenster; der Stand steht schon in der Zeile.
    private var berechtigungen: some View {
        let fehlen = Freigaben.aktuell.fehlende
        return Button { Freigaben.aktuell.zeigen() } label: {
            HStack {
                Label("Berechtigungen", systemImage: "lock.shield")
                Spacer()
                Text(fehlen == 0 ? "vollständig" : "\(fehlen) \(fehlen == 1 ? "fehlt" : "fehlen")").foregroundStyle(.secondary)
                Image(systemName: "arrow.up.forward.square").foregroundStyle(.secondary)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onAppear { Freigaben.aktuell.lesen() }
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
            Text("Nur eine kleine Lasche bleibt sichtbar; mit der Maus darauf fährt das Deck herein. Gilt nicht bei verdeckter Menüleiste.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Mac-Menüleiste verdecken", isOn: wert(\.ohneMenueleiste))
            Text("Das Fenster füllt den Bildschirm samt Menüleiste und behält seine Titelleiste.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Animationen", isOn: wert(\.animationen))
        }
    }

    /// Eine Zeile der Plugin-Liste; ein Sammel-Plugin steht mit all seinen Teilen in einer.
    struct PluginEintrag: Identifiable {
        var name: String
        var module: [Modul]
        var id: String { module[0].rawValue }

        @MainActor static var alle: [PluginEintrag] { liste(Modul.allCases, sammlung: Plugins.sammlung) }

        static func liste(_ module: [Modul], sammlung: [String: String]) -> [PluginEintrag] {
            Dictionary(grouping: module) { sammlung[$0.rawValue] ?? $0.name }
                .map { PluginEintrag(name: $0.key, module: $0.value) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Eine eingeklappte Liste aller Plugins. Das aufgeklappte zeigt darunter seine Einstellungen;
    /// die Liste wird dafür an dieser Stelle geteilt, weil sich Abschnitte nicht schachteln lassen.
    @ViewBuilder private var pluginSchalter: some View {
        let alle = PluginEintrag.alle
        let teilung = alle.firstIndex { $0.id == offen }.map { $0 + 1 } ?? alle.count
        Section {
            ForEach(alle.prefix(teilung)) { pluginZeile($0) }
        }
        if teilung > 0, let eintrag = alle.prefix(teilung).last, eintrag.id == offen {
            pluginEinstellungen(eintrag)
        }
        if teilung < alle.count {
            Section {
                ForEach(alle.dropFirst(teilung)) { pluginZeile($0) }
            }
        }
    }

    private func aktiv(_ eintrag: PluginEintrag) -> Bool { eintrag.module.contains(where: store.config.aktiv) }

    private func pluginZeile(_ eintrag: PluginEintrag) -> some View {
        HStack(spacing: 8) {
            Button { offen = offen == eintrag.id ? nil : eintrag.id } label: {
                HStack(spacing: 8) {
                    Image(systemName: offen == eintrag.id ? "chevron.down" : "chevron.right")
                        .foregroundStyle(.secondary).frame(width: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(eintrag.name)
                        let stand = [Plugins.version(kennung: eintrag.id).map { "Version " + $0 },
                                     aktiv(eintrag) && eintrag.module.count == 1 ? Plugins[eintrag.id]?.status : nil]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                        if !stand.isEmpty { Text(stand).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(eintrag.name + (offen == eintrag.id ? ", einklappen" : ", ausklappen"))
            Toggle(eintrag.name, isOn: Binding { aktiv(eintrag) } set: { an in
                store.aendern { c in eintrag.module.forEach { c.schalten($0, an) } }
            })
            .labelsHidden()
        }
    }

    @ViewBuilder private func pluginEinstellungen(_ eintrag: PluginEintrag) -> some View {
        if !aktiv(eintrag) {
            Section { Text("Ausgeschaltet. Zum Einrichten erst einschalten.").foregroundStyle(.secondary) }
        } else {
            let plugins = eintrag.module.compactMap { Plugins[$0.rawValue] }
            if let p = plugins.first(where: { $0.einstellungenSymbol != nil }) {
                p.einstellungen()
            } else {
                Section {
                    Text(plugins.allSatisfy { $0.kacheln.isEmpty } ? "Keine Einstellungen. Du wählst die Aktion beim Belegen einer Taste."
                         : "Keine Einstellungen. Die Kacheln stellst Du beim Bearbeiten ein.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var bibliothek: some View {
        Section("Bibliothek") {
            Button("Bibliothek öffnen …") { editor.bibliothekZeigen() }
        }
        let standard = !store.config.layouts.contains { $0.name == "Standard" }
        // Anordnungen der Plugins, deren Kacheln noch in keinem Layout stecken.
        let vorlagen = Plugins.vorlagen(hochkant: false, store.config).filter { v in
            let arten = Set(v.bausteine.map(\.typ)).subtracting(["tasten"])
            return !store.config.layouts.contains { $0.kacheln.contains { arten.contains($0.typ.rawValue) } }
        }
        if standard || !vorlagen.isEmpty {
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
                ForEach(vorlagen, id: \.name) { v in
                    Button("Layout „\(v.name)“ hinzufügen") { store.aendern { $0.layouts.append(Layout(v)) } }
                }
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

    private func wert<W: Sendable>(_ pfad: WritableKeyPath<Config, W> & Sendable) -> Binding<W> {
        Binding { store.config[keyPath: pfad] } set: { neu in store.aendern { $0[keyPath: pfad] = neu } }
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
            Button("Alle Berechtigungen prüfen …") { Freigaben.aktuell.zeigen() }
            if touch.freigabeFehlt {
                Text("Für die Touch-Bedienung braucht TouchDeck zwei Freigaben. Jeweils „Öffnen“ wählen, TouchDeck einschalten und danach neu starten.")
                    .font(.callout)
                freigabe("1. Eingabeüberwachung", touch.darfLesen, lesen: true)
                freigabe("2. Bedienungshilfen", touch.darfKlicken, lesen: false)
                Button("TouchDeck neu starten") { touch.neuerProgrammstart() }
                Text("Steht der Schalter schon auf „an“ und es geht trotzdem nicht, ist der Eintrag veraltet:")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Berechtigungen zurücksetzen und neu starten") { touch.freigabenZuruecksetzen() }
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
