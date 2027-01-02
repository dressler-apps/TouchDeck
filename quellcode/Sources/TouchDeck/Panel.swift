import SwiftUI

/// Rechts im Bearbeitungsmodus: stellt ein, was gerade ausgewählt ist.
struct Panel: View {
    @Environment(LayoutEditor.self) private var editor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            pfad
            Divider()
            if let b = editor.baustein {
                if b.kachel.typ == .tasten || b.kachel.typ == .einzeltaste, let platz = editor.platz {
                    TastenPanel(platz: platz).id(platz)
                    Divider()
                    // Beim Antippen ist immer eine Taste gewählt; das ganze Feld braucht deshalb einen eigenen Knopf.
                    Button((b.kachel.typ == .einzeltaste ? "Baustein" : "Ganzes Tastenfeld") + (b.alle == true ? " von allen Seiten entfernen" : " von dieser Seite entfernen"), systemImage: "trash", role: .destructive) {
                        editor.entfernen(b)
                        editor.auswaehlen(nil)
                    }
                    .padding(12)
                } else {
                    ModulPanel(baustein: b).id(b.id)
                }
            } else if editor.app {
                AppPanel()
            } else {
                LayoutPanel()
            }
        }
        .controlSize(.large)
        .background(Color(hex: 0x1C202B))
    }

    /// App › Layout › Modul › Taste; jeder Teil führt dorthin zurück.
    private var pfad: some View {
        HStack(spacing: 6) {
            Button("App") { editor.auswaehlen(nil, app: true) }
            if !(editor.app && editor.baustein == nil) {
                Text("›").foregroundStyle(.secondary)
                Button(editor.layout.name) { editor.auswaehlen(nil) }
            }
            if let b = editor.baustein {
                Text("›").foregroundStyle(.secondary)
                Button(LayoutEditor.name(b.kachel)) { editor.auswaehlen(b.id) }
                if (b.kachel.typ == .tasten || b.kachel.typ == .einzeltaste) && editor.platz != nil {
                    Text("›").foregroundStyle(.secondary)
                    Text("Taste")
                }
            }
        }
        .buttonStyle(.link)
        .lineLimit(1)
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}

extension LayoutEditor {
    static func name(_ kachel: Kachel) -> String {
        arten.first { $0.kachel.typ == kachel.typ }?.name ?? "Baustein"
    }
}

private struct LayoutPanel: View {
    @Environment(LayoutEditor.self) private var editor

    var body: some View {
        Form {
            Section("Layout") {
                LabeledContent("Name") { Button(editor.layout.name + " …") { editor.umbenennen() } }
                Picker("Format", selection: Binding { editor.layout.format ?? "8:3" } set: { editor.formatWaehlen($0) }) {
                    ForEach(Layout.formate, id: \.self) { Text($0).tag($0) }
                }
                if editor.layouts.count > 1 {
                    Picker("Ohne \(Plugins.geraetName)", selection: Binding { editor.layout.ohnePult ?? "" } set: { editor.ohnePultWaehlen($0.isEmpty ? nil : $0) }) {
                        Text("Dieses Layout").tag("")
                        ForEach(editor.layouts.filter { $0.id != editor.layout.id }) { Text("„\($0.name)“ zeigen").tag($0.id) }
                    }
                }
            }
            SeitenAbschnitt()
            Section("Bibliothek") {
                Button("Bibliothek öffnen …") { editor.bibliothekZeigen() }
                if let a = editor.ablage, a.kachel != nil { Button("Kopierte Kachel einfügen") { editor.einfuegen(a) } }
            }
            Section("Verwalten") {
                Menu("Neues Layout") {
                    Button("Leer …") { editor.neu(aus: nil) }
                    Button("Kopie von diesem …") { editor.neu(aus: editor.layout) }
                    ForEach(editor.vorlagen) { v in Button("Aus Vorlage „\(v.name)“ …") { editor.neu(aus: v) } }
                }
                Button("Speichern unter …") { editor.speichernUnter() }
                Button("Als Vorlage sichern …") { editor.vorlageSichern() }
                if editor.layouts.count > 1 { Button("Layout löschen …") { editor.loeschen() } }
            }
            Section {
                Text("Antippen wählt einen Baustein oder eine Taste. Ziehen verschiebt, der Griff unten rechts ändert die Größe.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// Einstellungen des gewählten Bausteins; jede Änderung wirkt sofort.
private struct ModulPanel: View {
    @Environment(LayoutEditor.self) private var editor
    var baustein: Baustein

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Verdoppeln", systemImage: "plus.square.on.square") { editor.verdoppeln(baustein) }
                Button("Kopieren", systemImage: "doc.on.doc") { editor.ablage = editor.modulEintrag(baustein) }
                Button("In Bibliothek", systemImage: "star") { editor.modulSpeichern(baustein) }
                Menu("Mehr", systemImage: "ellipsis.circle") {
                    if let v = editor.ablage?.kachel, let neu = baustein.kachel.mitEinstellungen(von: v) {
                        Button("Nur Einstellungen einfügen") {
                            var b = baustein
                            b.kachel = neu
                            editor.setzen(b)
                        }
                    }
                    if let id = baustein.kachel.vorlage, let e = editor.eintrag(id) {
                        Button("Vorlage „\(e.name)“ aktualisieren …") { editor.vorlageAktualisieren(id, baustein: baustein) }
                        Button("Auf alle übertragen …") { editor.aufAlleUebertragen(id) }
                    }
                    Button("Aus Bibliothek …") { editor.bibliothekZeigen() }
                }
                .fixedSize()
                Spacer()
                Button("Entfernen", systemImage: "trash", role: .destructive) { editor.entfernen(baustein) }
            }
            .labelStyle(.iconOnly)
            .padding(12)
            Divider()
            Form {
                if editor.seitenzahl > 1 || baustein.alle == true {
                    Section("Seiten") {
                        Toggle("Auf allen Seiten zeigen", isOn: Binding {
                            editor.baustein?.alle == true
                        } set: { an in editor.aufAllenSeiten(baustein.id, an) })
                    }
                }
                ModulFelder(kachel: Binding {
                    editor.baustein?.kachel ?? baustein.kachel
                } set: { neu in
                    guard var b = editor.baustein, b.id == baustein.id, b.kachel != neu else { return }
                    // Tippen im Titel ist ein Schritt, nicht einer je Buchstabe.
                    var nurTitel = b.kachel
                    nurTitel.titel = neu.titel
                    if nurTitel == neu { editor.sammeln = "titel-" + b.id }
                    b.kachel = neu
                    editor.setzen(b)
                }, maasse: (baustein.w, baustein.h))
                if let titel = Plugins.ersatzTitel(baustein.kachel.typ) { ersatzWahl(titel) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            if baustein.kachel.typ == .tasten { SeitenLeiste().padding(.horizontal, 12).padding(.bottom, 8) }
        }
    }

    /// Module, die an die Stelle treten können: alle außer denen desselben Plugins.
    private var angebot: [(name: String, w: Int, h: Int, kachel: Kachel)] {
        LayoutEditor.arten.filter { Plugins.fuer($0.kachel.typ)?.kennung != Plugins.fuer(baustein.kachel.typ)?.kennung && $0.kachel.typ != .tasten && editor.store.config.angebot($0.kachel.typ) }
    }

    @ViewBuilder private func ersatzWahl(_ titel: String) -> some View {
        let jetzt = editor.baustein ?? baustein
        Section(titel) {
            Picker("Dann", selection: Binding {
                jetzt.ersatz.map { $0.typ.rawValue } ?? (jetzt.weicht == true ? "frei" : "")
            } set: { wahl in
                var b = jetzt
                b.weicht = wahl == "frei" ? true : nil
                b.ersatz = angebot.first { $0.kachel.typ.rawValue == wahl }?.kachel
                editor.setzen(b)
            }) {
                Text("Stehen lassen").tag("")
                Text("Platz freigeben").tag("frei")
                Divider()
                ForEach(angebot, id: \.kachel.typ) { Text("Ersatz: \($0.name)").tag($0.kachel.typ.rawValue) }
            }
        }
        if let ersatz = jetzt.ersatz {
            ModulFelder(kachel: Binding {
                editor.baustein?.ersatz ?? ersatz
            } set: { neu in
                guard var b = editor.baustein, b.id == baustein.id, b.ersatz != neu else { return }
                b.ersatz = neu
                editor.setzen(b)
            }, maasse: (jetzt.w, jetzt.h))
        }
    }
}

private struct SeitenLeiste: View {
    @Environment(Tastatur.self) private var tastatur

    var body: some View {
        HStack {
            if tastatur.ordner.isEmpty {
                Button("Vorige Seite", systemImage: "chevron.left") { tastatur.blaettern(-1) }
                Text("Seite \(min(tastatur.seite, tastatur.seitenzahl - 1) + 1)/\(tastatur.seitenzahl)")
                Button("Nächste Seite", systemImage: "chevron.right") { tastatur.blaettern(1) }
                Spacer()
            } else {
                Button("Ordner verlassen", systemImage: "arrow.up.left") { tastatur.ordnerVerlassen() }
                Spacer()
            }
        }
        .labelStyle(.iconOnly)
    }
}

/// Belegung, Verhalten und Aussehen der gewählten Taste.
private struct TastenPanel: View {
    @Environment(Tastatur.self) private var tastatur
    @Environment(LayoutEditor.self) private var editor
    var platz: Int
    /// Geöffneter Schritt einer Sequenz.
    @State private var schritt: Int?

    var body: some View {
        let taste = tastatur.feld[String(platz)]
        let fest = taste?.art == .zurueck && !tastatur.ordner.isEmpty
        VStack(spacing: 0) {
            if !fest {
                HStack {
                    Button("Kopieren", systemImage: "doc.on.doc") { editor.tasteKopieren(platz) }.disabled(taste == nil)
                    Button("Einfügen", systemImage: "doc.on.clipboard") {
                        if let t = editor.ablage?.taste { editor.tasteEinfuegen(t, auf: platz) }
                    }
                    .disabled(editor.ablage?.taste == nil)
                    Button("In Bibliothek", systemImage: "star") { editor.tasteSpeichern(platz) }.disabled(taste == nil)
                    Menu("Mehr", systemImage: "ellipsis.circle") {
                        if let taste, let v = editor.ablage?.taste, let neu = taste.mitEinstellungen(von: v) {
                            Button("Nur Einstellungen einfügen") { tastatur.setzen(platz, neu) }
                        }
                        if let taste, let id = taste.vorlage, let e = editor.eintrag(id) {
                            Button("Vorlage „\(e.name)“ aktualisieren …") { editor.vorlageAktualisieren(id, taste: taste) }
                            Button("Auf alle übertragen …") { editor.aufAlleUebertragen(id) }
                        }
                        Button("Aus Bibliothek …") { editor.bibliothekZeigen(platz: platz) }
                    }
                    .fixedSize()
                    Spacer()
                    Button("Taste leeren", systemImage: "trash", role: .destructive) { tastatur.entfernen(platz) }.disabled(taste == nil)
                }
                .labelStyle(.iconOnly)
                .padding(12)
                Divider()
            }
            Form {
                if fest {
                    // Die Taste „Zurück“ oben links in einem Ordner bleibt, sonst käme man nicht mehr heraus.
                    Text("„Zurück“ bleibt im Ordner.").foregroundStyle(.secondary)
                } else if let taste, let i = schritt, taste.schritte?.indices.contains(i) == true {
                    Section {
                        Button("Zurück zur Sequenz", systemImage: "chevron.left") { schritt = nil }
                        LabeledContent("Schritt \(i + 1)", value: Tastenart(taste.schritte![i].art)?.name ?? "")
                    }
                    TasteFelder(taste: schrittBindung(i), schritt: true)
                } else if let taste {
                    Section {
                        LabeledContent("Art") {
                            Menu(Tastenart(taste.art)?.name ?? "Zurück") {
                                ForEach(arten) { art in
                                    Button(art.name, systemImage: art.symbol) { belegen(art) }
                                }
                            }
                            .fixedSize()
                        }
                        if taste.art == .ordner { Button("Ordner öffnen") { tastatur.druecken(platz) } }
                    }
                    TasteFelder(taste: bindung, schrittOeffnen: { schritt = $0 })
                } else {
                    Button("Aus Bibliothek …", systemImage: "star") { editor.bibliothekZeigen(platz: platz) }
                    Section("Belegen mit") {
                        ForEach(arten) { art in
                            Button { belegen(art) } label: {
                                Label(art.name, systemImage: art.symbol).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            SeitenLeiste().padding(.horizontal, 12).padding(.bottom, 8)
        }
    }

    /// Ordner brauchen ein Tastenfeld; auf einer Einzeltaste gibt es sie nicht.
    private var arten: [Tastenart] {
        editor.store.config.tastenarten(schritt: false).filter { platz < Tastatur.einzeln || $0 != .ordner }
    }

    private func belegen(_ art: Tastenart) {
        Dialog.nachher { belegt(art) }
    }

    private func belegt(_ art: Tastenart) {
        let alt = tastatur.feld[String(platz)]
        guard let neu = tastatur.neueTaste(art, alt: alt) else { return }
        schritt = nil
        tastatur.setzen(platz, neu)
    }

    private var bindung: Binding<Taste> {
        Binding {
            tastatur.feld[String(platz)] ?? Taste(art: .zurueck)
        } set: { neu in
            guard let alt = tastatur.feld[String(platz)], alt != neu else { return }
            // Tippen ist ein Schritt, nicht einer je Buchstabe.
            var nurText = alt
            nurText.titel = neu.titel
            if nurText == neu { editor.sammeln = "titel-\(platz)" }
            if alt.art == .text { editor.sammeln = "text-\(platz)" }
            tastatur.setzen(platz, neu)
        }
    }

    private func schrittBindung(_ i: Int) -> Binding<Taste> {
        Binding {
            bindung.wrappedValue.schritte.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? Taste(art: .pause)
        } set: { neu in
            var t = bindung.wrappedValue
            guard t.schritte?.indices.contains(i) == true else { return }
            t.schritte![i] = neu
            if neu.art == .text { editor.sammeln = "schritt-\(platz)-\(i)" }
            bindung.wrappedValue = t
        }
    }
}
