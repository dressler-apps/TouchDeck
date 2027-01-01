import SwiftUI

/// Die Einstellungen einer Taste oder eines Sequenzschritts: Inhalt, Verhalten, Aussehen.
struct TasteFelder: View {
    @Environment(Tastatur.self) private var tastatur
    @Environment(SQ.self) private var sq
    @Binding var taste: Taste
    var schritt = false
    var schrittOeffnen: (Int) -> Void = { _ in }

    var body: some View {
        Section("Inhalt") { inhalt }
        if hatVerhalten { Section("Verhalten") { verhalten } }
        if !schritt { Section("Aussehen") { aussehen } }
    }

    private var hatVerhalten: Bool {
        switch taste.art {
        case .sq: taste.sq.map { $0.funktion.hatKanal } ?? false
        default: pluginVerhalten != nil
        }
    }

    private var pluginDaten: Binding<TasteDaten> { Binding { taste.daten } set: { taste.daten = $0 } }

    private var pluginVerhalten: AnyView? {
        Plugins.fuer(taste.art)?.tasteVerhalten(taste.art.rawValue, pluginDaten).map { AnyView($0.environment(\.istSchritt, schritt)) }
    }

    @ViewBuilder private var inhalt: some View {
        switch taste.art {
        case .programm:
            ZielZeile(titel: "Programm", wert: taste.ziel.map { ($0 as NSString).lastPathComponent } ?? "wählen") {
                uebernehmen(tastatur.programmFragen(vorher: taste.ziel))
            }
        case .datei:
            ZielZeile(titel: "Datei", wert: taste.ziel.map { ($0 as NSString).lastPathComponent } ?? "wählen") {
                uebernehmen(tastatur.dateiFragen())
            }
        case .adresse:
            Uebernahmefeld(titel: "Adresse", hinweis: "z. B. apple.com", wert: taste.ziel ?? "") { text in
                guard let url = Tastenplan.adresse(text) else { return Dialog.melden("Das ist keine Webadresse.") }
                var neu = taste
                let alt = taste.ziel.flatMap { URL(string: $0)?.host?.replacingOccurrences(of: "www.", with: "") }
                if neu.titel == nil || neu.titel == alt { neu.titel = url.host?.replacingOccurrences(of: "www.", with: "") }
                neu.ziel = url.absoluteString
                taste = neu
            }
        case .kuerzel:
            KuerzelAufnahme(kuerzel: taste.kuerzel) { k in
                var neu = taste
                if neu.titel == nil || neu.titel == taste.kuerzel?.name { neu.titel = k.name }
                neu.kuerzel = k
                taste = neu
            }
            .frame(width: 260, height: 34)
            Text("Antippen, dann die Kombination drücken.").font(.caption).foregroundStyle(.secondary)
        case .text:
            RohText(text: Binding { taste.ziel ?? "" } set: { taste.ziel = $0 }).frame(height: 120)
            Text("Dieser Text wird im vorderen Programm geschrieben.").font(.caption).foregroundStyle(.secondary)
        case .medien:
            Picker("Aktion", selection: Binding { taste.ziel ?? "" } set: { taste.ziel = $0 }) {
                ForEach(MedienAktion.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
        case .layout:
            Picker("Layout", selection: Binding { taste.ziel ?? "" } set: { id in
                var neu = taste
                let namen = tastatur.layouts
                if neu.titel == nil || neu.titel == namen.first(where: { $0.id == taste.ziel })?.name {
                    neu.titel = namen.first { $0.id == id }?.name
                }
                neu.ziel = id
                taste = neu
            }) {
                ForEach(tastatur.layouts) { Text($0.name).tag($0.id) }
            }
        case .pause:
            Stepper("Pause: \(taste.ziel ?? "1") s", value: Binding {
                Double(taste.ziel ?? "") ?? 1
            } set: { taste.ziel = String($0) }, in: 0.5...60, step: 0.5)
        case .sq:
            sqInhalt
        case .mehrfach:
            sequenz
        case .ordner:
            Text("\(max((taste.tasten?.count ?? 1) - 1, 0)) Tasten im Ordner").foregroundStyle(.secondary)
        case .zurueck, .seiteVor, .seiteZurueck:
            Text("Hier gibt es nichts zu wählen.").foregroundStyle(.secondary)
        default:
            if let p = Plugins.fuer(taste.art) {
                p.tasteEinstellungen(taste.art.rawValue, pluginDaten).environment(\.istSchritt, schritt)
            } else {
                Text("Das Plugin dieser Taste fehlt. Die Belegung bleibt erhalten.").foregroundStyle(.secondary)
            }
        }
    }

    private func uebernehmen(_ neu: Taste?) {
        guard let neu else { return }
        var t = taste
        // Ein selbst vergebener Titel bleibt.
        let alt = taste.ziel.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        if t.titel == nil || t.titel == alt || t.titel == taste.ziel.map({ ($0 as NSString).lastPathComponent }) { t.titel = neu.titel }
        t.art = neu.art
        t.ziel = neu.ziel
        taste = t
    }

    @ViewBuilder private var verhalten: some View {
        switch taste.art {
        case .sq:
            SQGestenWahl(tippen: sqFeld(\.tippen), doppelt: sqFeld(\.doppelt), halten: sqFeld(\.halten), vorgabe: taste.sq ?? SQTaste())
        default:
            pluginVerhalten
        }
    }

    private func sqFeld<W: Sendable>(_ pfad: WritableKeyPath<SQTaste, W> & Sendable) -> Binding<W> {
        Binding { (taste.sq ?? SQTaste())[keyPath: pfad] } set: {
            var s = taste.sq ?? SQTaste()
            s[keyPath: pfad] = $0
            taste.sq = s.passend
        }
    }

    @ViewBuilder private var sqInhalt: some View {
        let s = taste.sq ?? SQTaste()
        Picker("Funktion", selection: sqFeld(\.funktion)) {
            // Lauter/Leiser ersetzt der Regler (Pegeltaste halten); alte Tasten behalten ihre Funktion.
            ForEach(SQTaste.Funktion.allCases.filter { ![.lauter, .leiser].contains($0) || $0 == s.funktion }, id: \.self) { Text($0.name).tag($0) }
        }
        if s.funktion.hatKanal {
            KanalFelder(art: sqFeld(\.art), nummer: sqFeld(\.nummer), zweiter: sqFeld(\.zweiter),
                        aux: s.funktion == .mute || s.funktion == .waehlen ? nil : sqFeld(\.aux),
                        arten: SQArt.allCases.filter { s.funktion == .mute || $0.hatPegel },
                        gewaehlt: s.funktion == .waehlen ? nil : Binding {
                            s.gewaehlt == true
                        } set: { sqFeld(\.gewaehlt).wrappedValue = $0 ? true : nil })
        }
        switch s.funktion {
        case .lauter, .leiser:
            Picker("Schritt", selection: sqFeld(\.db)) {
                ForEach([1.0, 2, 3, 6], id: \.self) { Text("\(Int($0)) dB").tag($0) }
            }
        case .pegelSetzen:
            Picker("Zielwert", selection: sqFeld(\.db)) {
                ForEach([10.0, 5, 3, 0, -3, -5, -6, -10, -15, -20, -30, -40, -90], id: \.self) {
                    Text($0 <= -90 ? "−∞" : "\(Int($0)) dB").tag($0)
                }
            }
        case .szene:
            Picker("Szene", selection: sqFeld(\.nr)) {
                ForEach(1...300, id: \.self) { n in Text(sq.szenen[n].map { "\(n)  \($0)" } ?? "\(n)").tag(n) }
            }
        case .sends:
            Picker("Mix", selection: sqFeld(\.nr)) {
                ForEach(0...16, id: \.self) { n in
                    Text(SQAnsichtTaste(art: .mix, nummer: n).bezeichnung + (n > 0 && sq.verbunden ? "  " + sq.zielName(n) : "")).tag(n)
                }
            }
        case .softKey:
            Picker("SoftKey", selection: sqFeld(\.nr)) {
                ForEach(1...16, id: \.self) { Text("\($0)").tag($0) }
            }
        case .fx:
            Picker("FX-Gerät", selection: sqFeld(\.nr)) {
                ForEach(1...SQFX.plaetze, id: \.self) { n in Text("FX \(n)" + (sq.fxTyp(n - 1).map { "  " + SQFX.typName($0) } ?? "")).tag(n) }
            }
        case .usb:
            Picker("Befehl", selection: sqFeld(\.befehl)) {
                ForEach(SQTaste.usbBefehle.indices, id: \.self) { Text(SQTaste.usbBefehle[$0]).tag($0) }
            }
            Picker("Player", selection: sqFeld(\.multitrack)) {
                Text("Stereo").tag(false)
                Text("Multitrack").tag(true)
            }
        case .mute, .pegel, .tempo, .waehlen:
            EmptyView()
        }
    }

    @ViewBuilder private var sequenz: some View {
        let schritte = taste.schritte ?? []
        ForEach(Array(schritte.enumerated()), id: \.offset) { i, s in
            HStack {
                Button { schrittOeffnen(i) } label: {
                    Text("\(i + 1). \(Plugins.fuer(s.art).map { "\($0.name): " + $0.tasteKurz(s.art.rawValue, s.daten) } ?? s.kurz)").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button("Nach oben", systemImage: "arrow.up") { taste.schritte?.swapAt(i, i - 1) }.disabled(i == 0)
                Button("Nach unten", systemImage: "arrow.down") { taste.schritte?.swapAt(i, i + 1) }.disabled(i == schritte.count - 1)
                Button("Entfernen", systemImage: "trash") { taste.schritte?.remove(at: i) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        Menu("Schritt hinzufügen") {
            ForEach(tastatur.store.config.tastenarten(schritt: true)) { art in
                Button(art.name, systemImage: art.symbol) {
                    Dialog.nachher {
                        guard let neu = tastatur.neueTaste(art, schritt: true) else { return }
                        taste.schritte = (taste.schritte ?? []) + [neu]
                        schrittOeffnen(schritte.count)
                    }
                }
            }
        }
        Text("Antippen: von oben nach unten. Halten: rückwärts ausschalten. Nochmal drücken bricht ab.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func zeichenWaehlen() {
        let vorschlag = Plugins.fuer(taste.art)?.tasteZeichen(taste.art.rawValue, taste.daten)
        guard let neu = SymbolWahl.zeigen(Tastenzeichen(zeichen: taste.zeichen, farbe: taste.zeichenfarbe), vorschlag: vorschlag)
        else { return }
        var t = taste
        (t.zeichen, t.zeichenfarbe) = (neu.zeichen, neu.farbe)
        // Ein eigenes Bild würde das Zeichen verdecken.
        if neu.zeichen != nil { t.bild = nil }
        taste = t
    }

    @ViewBuilder private var aussehen: some View {
        TextField("Titel", text: Binding { taste.titel ?? "" } set: { taste.titel = $0.isEmpty ? nil : $0 },
                  prompt: Text(taste.art == .sq ? "Name vom Pult" : "ohne"))
        // SQ-Tasten zeigen Text und Pegel; ein Zeichen haben dort nur die Player-Tasten.
        if taste.art != .sq || taste.sq?.funktion == .usb {
            LabeledContent("Zeichen") {
                HStack {
                    if let bild = taste.zeichen.flatMap(Symbole.bild) {
                        Image(nsImage: bild).renderingMode(.template).resizable().scaledToFit().frame(width: 22, height: 22)
                    }
                    Button("Symbol wählen …") { Dialog.nachher { zeichenWaehlen() } }
                }
            }
        }
        Button("Eigenes Bild wählen …") { if let pfad = tastatur.bildFragen() { taste.bild = pfad } }
        if taste.bild != nil { Button("Bild entfernen") { taste.bild = nil } }
    }
}
