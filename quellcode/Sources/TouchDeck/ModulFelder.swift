import SwiftUI

/// Die Einstellungen eines Moduls: Inhalt, Verhalten, Aussehen. Leere Bereiche fehlen.
struct ModulFelder: View {
    @Environment(Messwerte.self) private var messwerte
    @Environment(Tastatur.self) private var tastatur
    @Environment(ConfigStore.self) private var store
    @Environment(SQ.self) private var sq
    @Environment(LayoutEditor.self) private var editor
    @Binding var kachel: Kachel
    /// Größe des Bausteins in Rasterfeldern.
    var maasse: (w: Int, h: Int)

    var body: some View {
        felder
        antippen
    }

    /// Für Kacheln, die sonst nichts mit dem Antippen anfangen.
    @ViewBuilder private var antippen: some View {
        if let standard = Oeffnen.standard(kachel, haAdresse: store.config.haAdresse) ?? kachel.oeffnet {
            Section("Beim Antippen") {
                LabeledContent("Öffnet") {
                    Text(Oeffnen.ziel(kachel, haAdresse: store.config.haAdresse).map(Oeffnen.name) ?? "nichts").lineLimit(1)
                }
                Button("Andere App oder Datei …") { Dialog.nachher { zielWaehlen() } }
                Uebernahmefeld(titel: "Webadresse", hinweis: "https://…", wert: kachel.oeffnet?.contains("://") == true ? kachel.oeffnet ?? "" : "") { text in
                    let t = text.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { kachel.oeffnet = t.contains("://") ? t : "https://" + t }
                }
                if kachel.oeffnet != "" { Button("Nichts öffnen") { kachel.oeffnet = "" } }
                if kachel.oeffnet != nil { Button("Wieder Standard (\(Oeffnen.name(standard)))") { kachel.oeffnet = nil } }
            }
        }
    }

    private func zielWaehlen() {
        let wahl = NSOpenPanel()
        wahl.directoryURL = URL(fileURLWithPath: "/Applications")
        wahl.canChooseDirectories = true
        Dialog.vorn(wahl)
        if wahl.runModal() == .OK, let url = wahl.url { kachel.oeffnet = url.path }
    }

    @ViewBuilder private var felder: some View {
        switch kachel.typ {
        case .sensor:
            Section("Inhalt") {
                messwert("Hauptwert", \.haupt)
                messwert("Zweiter Wert", \.zweit)
                if kachel.zweit?.isEmpty == false { Button("Zweiten Wert entfernen") { kachel.zweit = nil } }
            }
            Section("Aussehen") { titel; Farbwahl(farbe: $kachel.farbe, ohne: "cyan") }
        case .laufwerke:
            Section("Inhalt") { laufwerke }
            Section("Aussehen") { titel }
        case .wetter:
            Section("Inhalt") {
                Toggle("Allgemeines Wetter", isOn: Binding { kachel.darstellung == "allgemein" } set: { kachel.darstellung = $0 ? "allgemein" : nil })
                Text("Zeigt nie Flugampel, Kp-Wert und goldene Stunde. Ort und Vorhersagetage gelten für alle Wetterkacheln.")
                    .foregroundStyle(.secondary)
            }
        case .haWert:
            Section("Inhalt") {
                ZielZeile(titel: "Gerät", wert: kachel.entitaet.map { messwerte.ha.zustaende[$0]?.name ?? $0 } ?? "wählen") {
                    guard let id = tastatur.haWaehlen(.alles, "Gerät wählen", vorher: kachel.entitaet.map { [$0] } ?? [])?.first else { return }
                    var neu = kachel
                    neu.entitaet = id
                    neu.titel = nil
                    // Was sich gefahrlos schalten lässt, bekommt gleich den Schalter.
                    neu.darstellung = HomeAssistant.schaltbar.contains(String(id.prefix { $0 != "." })) ? "schalter" : nil
                    kachel = neu
                }
            }
            Section("Aussehen") {
                titel
                Picker("Darstellung", selection: text(\.darstellung)) {
                    Text("Automatisch").tag("")
                    ForEach(HAAnzeige.Form.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
                }
                Text("Nur „Schalter“ schaltet beim Antippen.").font(.caption).foregroundStyle(.secondary)
            }
        case .uhr:
            Text("Die Uhr hat nichts einzustellen.").foregroundStyle(.secondary)
        case .zwischenablage:
            Section("Inhalt") {
                Text("Antippen kopiert einen Eintrag erneut. Die Liste steht nur im Arbeitsspeicher; Einträge aus Passwortprogrammen, die als vertraulich markiert sind, fehlen.")
                    .foregroundStyle(.secondary)
            }
            Section("Aussehen") { titel }
        case .programme:
            Section("Verhalten") { Text("Gedrückt halten beendet ein Programm, nach Rückfrage.").foregroundStyle(.secondary) }
            Section("Aussehen") { titel }
        case .downloads:
            Section("Verhalten") { Text("Antippen öffnet, gedrückt halten zeigt die Datei im Finder.").foregroundStyle(.secondary) }
            Section("Aussehen") { titel }
        case .timemachine:
            warnung("Gilt für jedes Ziel einzeln: Ist eines überfällig, blinkt die Kachel.")
            Section("Aussehen") { titel }
        case .spotify:
            Section("Bibliothek zeigt") {
                ForEach(SpotifyKachel.Reiter.allCases, id: \.self) { r in
                    Toggle(r.name, isOn: Binding {
                        SpotifyKachel.Reiter.gezeigt(kachel.reiter).contains(r)
                    } set: { an in
                        let jetzt = SpotifyKachel.Reiter.gezeigt(kachel.reiter)
                        kachel.reiter = SpotifyKachel.Reiter.wahl(SpotifyKachel.Reiter.allCases.filter { $0 == r ? an : jetzt.contains($0) })
                    })
                }
                Text("Alles aus: nur der Player, ohne Anmeldung.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Verhalten") {
                Text("Player: Antippen wie die Spotify-Tasten, halten und ziehen regelt die Lautstärke. Liste: Antippen öffnet oder spielt, halten spielt die Liste sofort oder reiht den Titel ein.")
                    .foregroundStyle(.secondary)
            }
        case .regenradar, .luft:
            Section("Inhalt") { Text("Gilt für den Ort, der unter „Wetter“ eingetragen ist.").foregroundStyle(.secondary) }
            Section("Aussehen") { titel }
        case .ton:
            Section("Inhalt") { Toggle("Nur regelbare Geräte zeigen", isOn: schalter("regelbar")) }
            Section("Aussehen") { titel }
        case .akku:
            Section("Aussehen") { titel }
        case .sqKachel:
            Section("Inhalt") { kanal(hauptweg: "Hauptfader") }
            Section("Verhalten") {
                SQGestenWahl(tippen: regler.tippen, doppelt: regler.doppelt, halten: regler.halten,
                             vorgabe: SQTaste(funktion: .pegel, art: regler.wrappedValue.art))
            }
            Section("Aussehen") { titel; Farbwahl(farbe: $kachel.farbe, ohne: "wie am Pult") }
        case .sqFader:
            Section("Inhalt") { kanal(hauptweg: "folgt der Ansicht") }
            Section("Verhalten") { Toggle("Gesperrt (nur anzeigen)", isOn: regler.gesperrt); zugTasten }
            Section("Aussehen") { titel; anzeigen; Farbwahl(farbe: $kachel.farbe, ohne: "wie am Pult") }
        case .sqBank:
            Section("Inhalt") {
                Text("Einzelne Kanäle: in der Bank auf den Namen eines Zuges tippen.").font(.callout).foregroundStyle(.secondary)
                bereiche
            }
            Section("Verhalten") {
                Toggle("Gesperrt (nur anzeigen)", isOn: regler.gesperrt)
                zugTasten
                Toggle("Folgt den Layer-Tasten", isOn: Binding { kachel.sq?.folgtLayer != false } set: { regler.wrappedValue.folgtLayer = $0 ? nil : false })
            }
            Section("Aussehen") { anzeigen; Farbwahl(farbe: $kachel.farbe, ohne: "wie am Pult") }
        case .sqBridge:
            Section("Inhalt") { bereiche }
            Section("Verhalten") {
                Toggle("Folgt den Layer-Tasten", isOn: Binding { kachel.sq?.folgtLayer == true } set: { regler.wrappedValue.folgtLayer = $0 ? true : nil })
            }
            Section("Aussehen") { Farbwahl(farbe: $kachel.farbe, ohne: "wie am Pult") }
        case .sqAnsicht:
            ansichten
        case .sqFXWahl:
            freieTasten(alle: (0..<SQFX.plaetze).map { SQAnsichtTaste(art: .geraet, nummer: $0) }) {
                (0..<SQFX.plaetze).map { SQAnsichtTaste(art: .geraet, nummer: $0) }
            }
        case .sqSoftKeys:
            freieTasten(alle: (0...16).map { SQAnsichtTaste(art: .softkey, nummer: $0) }) {
                (1...16).filter { (sq.softKeyBelegung($0)?.typ ?? 0) != 0 }.map { SQAnsichtTaste(art: .softkey, nummer: $0) }
                    + [SQAnsichtTaste(art: .softkey, nummer: 0)]
            }
        case .sqFX, .sqPlayer, .sqMehrspur, .sqSzenen:
            Text("Diese Kachel folgt dem Pult; hier gibt es nichts einzustellen.").foregroundStyle(.secondary)
        case .tasten:
            tastenfeld
        case .einzeltaste:
            Section("Taste") {
                LabeledContent("Belegung", value: kachel.taste.map { $0.titel ?? Tastenart($0.art)?.name ?? "belegt" } ?? "noch leer")
                Button("Taste belegen und einstellen …") {
                    if let id = editor.gewaehlt { editor.auswaehlen(id, platz: tastatur.einzelPlatz(id)) }
                }
            }
        default:
            if let p = Plugins.fuer(kachel.typ) {
                p.kachelEinstellungen(kachel.typ.rawValue, $kachel.daten)
                Section("Aussehen") {
                    titel
                    if let farbe = Verzeichnis.kachel(kachel.typ)?.farbe { Farbwahl(farbe: $kachel.farbe, ohne: farbe) }
                }
            }
        }
    }

    private var regler: Binding<SQRegler> {
        Binding { kachel.sq ?? SQRegler() } set: { kachel.sq = $0 }
    }

    private func text(_ pfad: WritableKeyPath<Kachel, String?> & Sendable) -> Binding<String> {
        Binding { kachel[keyPath: pfad] ?? "" } set: { kachel[keyPath: pfad] = $0.isEmpty ? nil : $0 }
    }

    private func warnung(_ hinweis: String) -> some View {
        Section("Warnung") {
            let tage = Binding { kachel.warnTage ?? KachelDaten.warnTageVorgabe } set: { kachel.warnTage = $0 }
            Stepper(tage.wrappedValue == 0 ? "Nicht blinken" : "Rot blinken nach \(tage.wrappedValue) Tagen",
                    value: tage, in: 0...90)
            Text(hinweis).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func schalter(_ wert: String) -> Binding<Bool> {
        Binding { kachel.darstellung == wert } set: { kachel.darstellung = $0 ? wert : nil }
    }

    private var titel: some View {
        TextField("Titel", text: text(\.titel), prompt: Text(
            kachel.typ == .sqFader || kachel.typ == .sqKachel ? "Name vom Pult" : kachel.typ == .haWert ? "Name aus Home Assistant" : "ohne"))
    }

    private func messwert(_ name: String, _ pfad: WritableKeyPath<Kachel, String?>) -> some View {
        ZielZeile(titel: name, wert: kachel[keyPath: pfad].flatMap { Messwerte.namen[$0] } ?? "keiner") {
            let werte = messwerte.werte
            if let id = ZielWahl.waehlen(store, vorher: kachel[keyPath: pfad].map { [$0] } ?? [], {
                Zielquellen.messwerte(werte, titel: name + " wählen")
            })?.first {
                kachel[keyPath: pfad] = id
            }
        }
    }

    /// Höchstens zwei passen nebeneinander.
    private var laufwerke: some View {
        let pfade = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes)?
            .map(\.path) ?? []
        let gewaehlt = kachel.laufwerke ?? []
        // Nicht angeschlossene bleiben wählbar, um sie abzuwählen.
        return ForEach(pfade + gewaehlt.filter { !pfade.contains($0) }, id: \.self) { pfad in
            Toggle(pfad, isOn: Binding {
                gewaehlt.contains(pfad)
            } set: { an in
                kachel.laufwerke = gewaehlt.filter { $0 != pfad } + (an ? [pfad] : [])
            })
            .disabled(gewaehlt.count >= 2 && !gewaehlt.contains(pfad))
        }
    }

    @ViewBuilder private func kanal(hauptweg: String) -> some View {
        KanalFelder(art: regler.art, nummer: regler.nummer, zweiter: regler.zweiter, aux: regler.aux, hauptweg: hauptweg,
                    gewaehlt: Binding { regler.wrappedValue.gewaehlt == true } set: { regler.wrappedValue.gewaehlt = $0 ? true : nil })
    }

    @ViewBuilder private var anzeigen: some View {
        if kachel.typ == .sqFader { Toggle("EQ-Bild, Gate und Comp", isOn: regler.eq) } else { Toggle("EQ", isOn: regler.eq) }
        Toggle("Gain-Regler", isOn: regler.gain)
        Toggle("Pan-Regler", isOn: regler.pan)
        Toggle("Pegelanzeige", isOn: regler.meter)
        Toggle("Mute-Taste", isOn: regler.mute)
    }

    @ViewBuilder private var bereiche: some View {
        // Wer hier Bereiche wählt, ersetzt die einzeln zugewiesenen Plätze.
        let r = Binding { kachel.sq ?? SQRegler() } set: {
            var neu = $0
            if neu.bereiche != (kachel.sq ?? SQRegler()).bereiche { neu.plaetze = nil }
            kachel.sq = neu
        }
        ForEach(r.wrappedValue.bereiche.indices, id: \.self) { i in
            VStack(alignment: .leading) { bereich(r, i) }
        }
        Button("Bereich hinzufügen") { r.wrappedValue.bereiche.append(SQBereich()) }
    }

    @ViewBuilder private func bereich(_ regler: Binding<SQRegler>, _ i: Int) -> some View {
        let b = Binding { i < regler.wrappedValue.bereiche.count ? regler.wrappedValue.bereiche[i] : SQBereich() }
            set: { if i < regler.wrappedValue.bereiche.count { regler.wrappedValue.bereiche[i] = $0 } }
        HStack {
            Text("Abschnitt \(i + 1)").font(.headline)
            Spacer()
            Button("Entfernen", systemImage: "trash") { regler.wrappedValue.bereiche.remove(at: i) }.labelStyle(.iconOnly)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), alignment: .leading)], alignment: .leading) {
            ForEach(0..<SQLayer.namen.count, id: \.self) { n in
                knopf("Layer " + SQLayer.namen[n], an: b.wrappedValue.ebene == n) { b.wrappedValue = SQBereich(ebene: n) }
            }
            knopf("Einzeln", an: b.wrappedValue.ebene == nil && b.wrappedValue.wahl != nil) {
                if b.wrappedValue.wahl == nil {
                    b.wrappedValue.wahl = b.wrappedValue.kanaele(sq).filter(\.hatSignal).map { SQPlatz($0) }
                }
                b.wrappedValue.ebene = nil
            }
            ForEach([(SQArt.input, "Eingänge"), (.fxreturn, "FX"), (.group, "Gruppen"), (.aux, "Aux"), (.lr, "LR"), (.matrix, "Matrix")], id: \.0) { art, name in
                knopf(name, an: b.wrappedValue.ebene == nil && b.wrappedValue.wahl == nil && b.wrappedValue.art == art) {
                    b.wrappedValue = SQBereich(art: art, von: 1, bis: min(art.anzahl, 12))
                }
            }
        }
        if b.wrappedValue.ebene == nil && b.wrappedValue.wahl != nil {
            Text("\(b.wrappedValue.wahl?.count ?? 0) Kanäle – an der Meterbridge auf den Kopf des Abschnitts tippen, dann „Einzeln“.")
                .font(.callout).foregroundStyle(.secondary)
        }
        if b.wrappedValue.ebene == nil && b.wrappedValue.wahl == nil && b.wrappedValue.art != .lr {
            Stepper("von \(b.wrappedValue.von)", value: b.von, in: 1...b.wrappedValue.art.anzahl)
            Stepper("bis \(b.wrappedValue.bis)", value: b.bis, in: 1...b.wrappedValue.art.anzahl)
        }
    }

    private func knopf(_ titel: String, an: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(titel).lineLimit(1).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 30)
                .background(RoundedRectangle(cornerRadius: 6).fill(an ? Color.accentColor : .gray.opacity(0.25)))
                .foregroundStyle(an ? .white : .primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var belegteGeraete: [Int] { (0..<SQFX.plaetze).filter { (sq.fxTyp($0) ?? 0) != 0 } }

    /// Reihenfolge, Auswahl und Beschriftung jeder einzelnen Taste.
    private func tastenListe(_ liste: [SQAnsichtTaste], alle: [SQAnsichtTaste], zurueck: String) -> some View {
        let r = regler
        return Section("Tasten") {
            ForEach(liste.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Text(liste[i].bezeichnung).frame(width: 90, alignment: .leading)
                    Uebernahmefeld(titel: "", hinweis: "Beschriftung vom Pult", wert: liste[i].titel ?? "") { text in
                        var neu = liste
                        neu[i].titel = text.isEmpty ? nil : text
                        r.wrappedValue.ansichten = neu
                    }
                    Button("Nach vorn", systemImage: "arrow.up") {
                        var neu = liste
                        neu.swapAt(i, i - 1)
                        r.wrappedValue.ansichten = neu
                    }
                    .disabled(i == 0)
                    Button("Entfernen", systemImage: "trash", role: .destructive) {
                        var neu = liste
                        neu.remove(at: i)
                        r.wrappedValue.ansichten = neu
                    }
                }
                .labelStyle(.iconOnly)
            }
            Menu("Taste hinzufügen") {
                ForEach(alle.filter { t in !liste.contains { $0.art == t.art && $0.nummer == t.nummer } }, id: \.self) { t in
                    Button(t.bezeichnung) { r.wrappedValue.ansichten = liste + [t] }
                }
            }
            Button(zurueck) { r.wrappedValue.ansichten = nil }
        }
    }

    @ViewBuilder private func freieTasten(alle: [SQAnsichtTaste], vorgabe: @escaping () -> [SQAnsichtTaste]) -> some View {
        if let liste = kachel.sq?.ansichten {
            tastenListe(liste, alle: alle, zurueck: "Wieder wie am Pult")
        } else {
            Section("Tasten") {
                Text("Zeigt, was am Pult belegt ist.").foregroundStyle(.secondary)
                Button("Jede Taste einzeln belegen …") { regler.wrappedValue.ansichten = vorgabe() }
            }
        }
    }

    @ViewBuilder private var zugTasten: some View {
        Toggle("Taste „Sel“", isOn: Binding { kachel.sq?.selTaste == true } set: { regler.wrappedValue.selTaste = $0 ? true : nil })
        Toggle("Taste „Sends on Fader“ (bei LR, Aux und FX-Send)", isOn: Binding { kachel.sq?.sendsTaste == true } set: { regler.wrappedValue.sendsTaste = $0 ? true : nil })
    }

    @ViewBuilder private var ansichten: some View {
        let r = regler
        if let liste = r.wrappedValue.ansichten {
            tastenListe(liste, alle: SQAnsichtTaste.alle, zurueck: "Wieder nach Anzahl belegen")
        } else {
            Section("Tasten") {
                Toggle("LR", isOn: r.lr)
                Stepper("Aux-Mixe: \(r.wrappedValue.mon)", value: r.mon, in: 0...12)
                Stepper("FX-Sends: \(r.wrappedValue.fx)", value: r.fx, in: 0...4)
                Stepper("Layer-Tasten: \(r.wrappedValue.ebenen)", value: r.ebenen, in: 0...6)
                Toggle("FX-Geräte: alle belegten", isOn: Binding {
                    r.wrappedValue.geraete == nil
                } set: { alle in
                    r.wrappedValue.geraete = alle ? nil : belegteGeraete
                })
                if r.wrappedValue.geraete != nil {
                    ForEach(0..<SQFX.plaetze, id: \.self) { slot in
                        Toggle("FX \(slot + 1)" + (sq.fxTyp(slot).map { "  " + SQFX.typName($0) } ?? ""), isOn: Binding {
                            r.wrappedValue.geraete?.contains(slot) == true
                        } set: { an in
                            var liste = (r.wrappedValue.geraete ?? []).filter { $0 != slot }
                            if an { liste.append(slot) }
                            r.wrappedValue.geraete = liste.sorted()
                        })
                    }
                }
                Button("Jede Taste einzeln belegen …") { r.wrappedValue.ansichten = r.wrappedValue.ansichtTasten(belegt: belegteGeraete) }
            }
        }
        Section("Layer am Pult") {
            Toggle("Layer-Tasten schalten auch das Pult um", isOn: Binding { r.wrappedValue.pultSchalten == true } set: { r.wrappedValue.pultSchalten = $0 ? true : nil })
            Toggle("Ebenenwahl am Pult übernehmen", isOn: Binding { r.wrappedValue.pultFolgen != false } set: { r.wrappedValue.pultFolgen = $0 ? nil : false })
        }
        Section("Aussehen") {
            Stepper("Tasten je Reihe: höchstens \(r.wrappedValue.proZeile)", value: r.proZeile, in: 3...12)
            Toggle("Zweite Zeile mit Namen", isOn: r.namen)
        }
    }

    @ViewBuilder private var tastenfeld: some View {
        let spalten = Binding { kachel.tastenSpalten ?? 5 } set: { kachel.tastenSpalten = $0 }
        let zeilen = Binding { kachel.tastenZeilen ?? 5 } set: { kachel.tastenZeilen = $0 }
        let ab = Binding { (kachel.tastenAb ?? 0) + 1 } set: { kachel.tastenAb = $0 - 1 }
        Section("Inhalt") {
            Stepper("Beginnt bei Tastenzeile \(ab.wrappedValue)", value: ab, in: 1...20)
            Text("Die Belegung bleibt je Platz erhalten; ein kleineres Feld blendet nur aus.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Aussehen") {
            Stepper("Spalten: \(spalten.wrappedValue)", value: spalten, in: 1...10)
            Stepper("Zeilen: \(zeilen.wrappedValue)", value: zeilen, in: 1...10)
            // Kantenlänge auf dem 10″-Display: ein Rasterfeld ist etwa 6,4 × 4,6 mm groß.
            let kante = min(Double(maasse.w) * 0.64 / Double(spalten.wrappedValue), Double(maasse.h) * 0.46 / Double(zeilen.wrappedValue))
            if kante < 1.5 {
                Text("Auf dem 10″-Display wären die Tasten nur etwa \(kante.formatted(.number.precision(.fractionLength(1)))) cm groß.")
                    .foregroundStyle(.orange)
            }
        }
    }
}
