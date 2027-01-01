import SwiftUI
import UniformTypeIdentifiers

/// Ein Feld aus Tasten; Größe, Spalten und Zeilen kommen aus dem Baustein.
struct TastenfeldView: View {
    @Environment(\.u) private var u
    @Environment(Tastatur.self) private var tastatur
    @Environment(LayoutEditor.self) private var editor
    var kachel: Kachel
    @State private var zug = TastenZug()

    var body: some View {
        let feld = tastatur.feld
        VStack(spacing: 0.6 * u) {
        GeometryReader { g in
            let mass = Tastenmass(g.size, spalten: kachel.tastenSpalten ?? 5, zeilen: kachel.tastenZeilen ?? 5, ab: kachel.tastenAb ?? 0, luecke: 1.6 * u)
            // Schrift und Zeichen wachsen und schrumpfen mit der Taste.
            let ku = mass.seite / 18
            ZStack(alignment: .topLeading) {
                ForEach(0..<mass.zeilen, id: \.self) { zeile in
                    ForEach(0..<mass.spalten, id: \.self) { spalte in
                        let platz = Tastenplan.platz(zeile + mass.ab, spalte)
                        let ort = mass.mitte(zeile, spalte)
                        TasteView(platz: platz, taste: feld[String(platz)], zug: zug, mass: mass, einheit: u)
                            .frame(width: mass.taste.width, height: mass.taste.height)
                            .position(ort)
                    }
                }
                // Die gezogene Taste hängt am Zeiger.
                if let von = zug.von, let taste = feld[String(von)] {
                    TasteView(platz: von, taste: taste, zug: TastenZug(), mass: mass, einheit: u)
                        .frame(width: mass.taste.width, height: mass.taste.height)
                        .opacity(0.85)
                        .shadow(color: .black, radius: 2 * ku, y: ku)
                        .position(zug.ort)
                        .allowsHitTesting(false)
                }
            }
            .environment(\.u, ku)
            .coordinateSpace(.named(TastenZug.raum))
        }
        }
        // Ein anderes Layout hat andere Seiten und Ordner: vorne anfangen.
        .onChange(of: tastatur.gezeigtesLayout) { tastatur.vonVorne() }
        .onChange(of: tastatur.seite) {
            editor.platz = nil
            tastatur.vonVorne()
        }
        .onChange(of: tastatur.ordner) { editor.platz = nil }
    }
}

/// Eine Taste als eigener Baustein; sie füllt ihn ganz.
struct EinzeltasteView: View {
    @Environment(\.u) private var u
    @Environment(Tastatur.self) private var tastatur
    @Environment(\.bausteinID) private var id
    @State private var zug = TastenZug()

    var body: some View {
        let platz = tastatur.einzelPlatz(id)
        GeometryReader { g in
            var mass = Tastenmass(g.size, spalten: 1, zeilen: 1)
            mass.taste = g.size
            mass.ursprung = .zero
            return TasteView(platz: platz ?? Tastatur.einzeln, taste: platz.flatMap { tastatur.feld[String($0)] }, zug: zug, mass: mass, einheit: u)
                .environment(\.u, mass.seite / 18)
        }
    }
}

/// Wo die Tasten eines Feldes liegen: sie füllen den Baustein bis an den Rand.
struct Tastenmass {
    var spalten: Int
    var zeilen: Int
    var ab: Int
    var taste: CGSize
    var ursprung: CGPoint
    var luecke: CGFloat
    /// Die kürzere Kante; danach richten sich Schrift und Zeichen.
    var seite: CGFloat { min(taste.width, taste.height) }

    /// Weiter als so wird eine Taste nicht gestreckt; der Rest bleibt außen frei.
    private static let streckung: CGFloat = 1.45

    init(_ groesse: CGSize, spalten: Int, zeilen: Int, ab: Int = 0, luecke: CGFloat = 0) {
        self.spalten = min(max(spalten, 1), 10)
        self.zeilen = min(max(zeilen, 1), 10)
        self.ab = min(max(ab, 0), 20)
        self.luecke = luecke
        var b = max((groesse.width - CGFloat(self.spalten - 1) * luecke) / CGFloat(self.spalten), 1)
        var h = max((groesse.height - CGFloat(self.zeilen - 1) * luecke) / CGFloat(self.zeilen), 1)
        b = min(b, h * Self.streckung)
        h = min(h, b * Self.streckung)
        taste = CGSize(width: b, height: h)
        ursprung = CGPoint(x: (groesse.width - CGFloat(self.spalten) * (b + luecke) + luecke) / 2,
                           y: (groesse.height - CGFloat(self.zeilen) * (h + luecke) + luecke) / 2)
    }

    func mitte(_ zeile: Int, _ spalte: Int) -> CGPoint {
        CGPoint(x: ursprung.x + CGFloat(spalte) * (taste.width + luecke) + taste.width / 2,
                y: ursprung.y + CGFloat(zeile) * (taste.height + luecke) + taste.height / 2)
    }

    /// Schlüssel der Taste unter dem Punkt.
    func platz(bei p: CGPoint) -> Int? {
        let spalte = Int(((p.x - ursprung.x + luecke / 2) / (taste.width + luecke)).rounded(.down))
        let zeile = Int(((p.y - ursprung.y + luecke / 2) / (taste.height + luecke)).rounded(.down))
        guard (0..<spalten).contains(spalte), (0..<zeilen).contains(zeile) else { return nil }
        return Tastenplan.platz(zeile + ab, spalte)
    }
}

struct TasteView: View {
    @Environment(\.u) private var u
    @Environment(Tastatur.self) private var tastatur
    @Environment(SQ.self) private var sq
    @Environment(SQReglerFenster.self) private var regler
    @Environment(LayoutEditor.self) private var editor
    @Environment(\.bausteinID) private var bausteinID
    var platz: Int
    var taste: Taste?
    var zug: TastenZug
    var mass: Tastenmass
    /// 1 % der Fensterhöhe; `u` ist hier auf die Taste skaliert.
    var einheit: CGFloat
    @State private var ziel = false
    @State private var gedrueckt = false
    @State private var bedienung = SQBedienung()
    @State private var haltenTask: Task<Void, Never>?
    @State private var gehalten = false
    @State private var zugweg = CGSize.zero
    /// Stand des Zugs, als der Regler aufging.
    @State private var reglerBeginn: CGFloat = 0

    var body: some View {
        flaeche
            .scaleEffect(gedrueckt && zug.von == nil ? 0.95 : 1)
            .opacity(zug.von == platz ? 0.3 : 1)
            .gesture(gesten)
            .contextMenu {
                if !editor.aktiv { Button("Bearbeiten …") { editor.beginnen(bausteinID, platz: platz) } }
            }
            .dropDestination(for: DropInhalt.self) { dinge, _ in
                guard editor.aktiv else { return false }
                switch dinge.first {
                case let .taste(von): tastatur.verschieben(von: von, nach: platz)
                case let .adresse(url):
                    if taste != nil && !Dialog.fragen("Diese Taste ersetzen?", knopf: "Ersetzen") { return false }
                    tastatur.ablegen(url, auf: platz)
                case nil: return false
                }
                return true
            } isTargeted: { ziel = $0 }
    }

    /// Beim Bearbeiten: wählen; „Zurück“ und ein zweiter Tipp auf einen Ordner blättern.
    private func angetippt() {
        if taste?.art == .zurueck && !tastatur.ordner.isEmpty
            || taste?.art == .ordner && editor.platz == platz && editor.gewaehlt == bausteinID {
            tastatur.druecken(platz)
        } else {
            editor.auswaehlen(bausteinID, platz: platz)
        }
    }

    /// Im Betrieb: Antippen löst aus, Halten öffnet Regler. Im Bearbeiten-Modus: Antippen wählt, Ziehen verschiebt.
    private var gesten: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(TastenZug.raum))
            .onChanged { d in
                guard let taste else { return }
                if editor.aktiv {
                    if platz < Tastatur.einzeln && hypot(d.translation.width, d.translation.height) > 1.5 * u { zug.von = platz }
                    if zug.von != nil { zug.ort = d.location }
                    return
                }
                let pegel = taste.art == .sq ? taste.sq.map(sq.aufgeloest).flatMap { $0.brauchtGesten ? $0 : nil } : nil
                if !gedrueckt {
                    gedrueckt = true
                    if let pegel {
                        bedienung.beginnen(pegel, sq: sq, fenster: regler) { tastatur.druecken(platz) }
                    }
                    gehalten = false
                    if tastatur.hatHalten(taste) {
                        haltenTask = Task {
                            try? await Task.sleep(for: .milliseconds(500))
                            guard !Task.isCancelled else { return }
                            gehalten = true
                            reglerBeginn = zugweg.height
                            tastatur.halten(platz)
                        }
                    }
                }
                zugweg = d.translation
                if tastatur.lautregler != nil {
                    tastatur.reglerZiehen(d.translation.height - reglerBeginn, strecke: 50 * einheit)
                    return
                }
                // Weggezogen, bevor gehalten war: nicht mehr halten.
                if !gehalten && hypot(d.translation.width, d.translation.height) > 4 * u { haltenTask?.cancel() }
                bedienung.bewegt(d.translation, einheit: einheit)
            }
            .onEnded { d in
                if let von = zug.von {
                    zug.von = nil
                    if let nach = mass.platz(bei: d.location), nach != von {
                        tastatur.verschieben(von: von, nach: nach)
                        editor.auswaehlen(bausteinID, platz: nach)
                    }
                    return
                }
                if editor.aktiv { return angetippt() }
                if istWischen(d.translation) {
                    gedrueckt = false
                    haltenTask?.cancel()
                    bedienung.abbrechen()
                    // Nach links wischen holt die nächste Seite.
                    return tastatur.blaettern(d.translation.width < 0 ? 1 : -1)
                }
                guard gedrueckt else { return }
                gedrueckt = false
                haltenTask?.cancel()
                if tastatur.lautregler != nil {
                    tastatur.reglerSchliessen()
                } else if bedienung.gedrueckt {
                    bedienung.loslassen()
                } else if !gehalten {
                    tastatur.druecken(platz)
                }
            }
    }

    /// Deutlich quer gezogen, ohne dass ein Regler offen oder die Taste schon gehalten war.
    private func istWischen(_ weg: CGSize) -> Bool {
        tastatur.seitenzahl > 1 && tastatur.ordner.isEmpty && tastatur.lautregler == nil && !bedienung.regelt
            && (taste == nil || !gehalten)
            && abs(weg.width) > 8 * einheit && abs(weg.width) > 2 * abs(weg.height)
    }

    /// Kanal, für den die Taste steht; bei SoftKeys der, den sie laut Pult stummschaltet.
    private func pultKanal(_ s: SQTaste) -> SQKanal? {
        if s.funktion == .softKey { return sq.softKeyBelegung(s.nr)?.mute }
        return s.funktion.hatKanal ? s.kanal : nil
    }

    /// SQ-Tasten tragen die Kanalfarbe vom Pult, abgedunkelt, damit die Schrift lesbar bleibt.
    private var grundfarbe: Color {
        let sonst = Color(hex: 0x262C3F)
        guard taste?.art == .sq, let s = taste?.sq.map(sq.aufgeloest), let k = pultKanal(s),
              let hex = sq.farbe(k.art, k.nummer), hex != 0 else { return sonst }
        return Color(hex: hex).mix(with: .black, by: 0.45)
    }

    private var flaeche: some View {
        let form = RoundedRectangle(cornerRadius: 2.6 * u)
        return ZStack {
                if taste == nil { Vertieft(radius: 2.6) } else { Erhaben(radius: 2.6, farbe: grundfarbe) }
                if let taste { inhalt(taste) }
            }
            .overlay(form.strokeBorder(ziel || zug.von != nil && mass.platz(bei: zug.ort) == platz ? Theme.cyan : .clear, lineWidth: 2))
            .overlay {
                if editor.aktiv && editor.gewaehlt == bausteinID && editor.platz == platz {
                    form.strokeBorder(Theme.orange, lineWidth: 4).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let taste, taste.art == .programm, tastatur.laufend.contains(taste.ziel ?? "") {
                    Circle().fill(Theme.gruen).frame(width: 1.8 * u, height: 1.8 * u).padding(1.2 * u)
                }
            }
            .contentShape(form)
    }

    @ViewBuilder private func inhalt(_ t: Taste) -> some View {
        if let pfad = t.bild, let bild = NSImage(contentsOfFile: pfad) {
            eigenes(t.titel, bild)
        } else {
            Group {
                switch t.art {
                // Ohne eigenes Zeichen zeigen diese Tasten das Symbol des Programms oder der Seite.
                case .programm where t.zeichen != nil, .datei where t.zeichen != nil, .adresse where t.zeichen != nil: symbol("questionmark", t.titel, Theme.text)
                default: standard(t)
                }
            }
            .environment(\.tastenzeichen, Tastenzeichen(zeichen: t.zeichen, farbe: t.zeichenfarbe))
        }
    }

    private func eigenes(_ titel: String?, _ bild: NSImage) -> some View {
        beschriftet(titel) {
            Image(nsImage: bild).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 1.6 * u))
        }
    }

    @ViewBuilder private func standard(_ t: Taste) -> some View {
        switch t.art {
        case .programm, .datei:
            beschriftet(t.titel) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: t.ziel ?? "")).resizable().scaledToFit()
            }
        case .adresse:
            // Das Symbol der Seite; solange keines da ist, der Globus.
            if let bild = WebIcons.gemeinsam.bild(t.ziel) {
                beschriftet(t.titel) {
                    Image(nsImage: bild).resizable().interpolation(.high).scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 1.6 * u))
                }
            } else {
                symbol("globe", t.titel, Theme.blau)
            }
        case .ordner: symbol("folder.fill", t.titel, Theme.gold)
        case .zurueck: symbol("arrow.uturn.backward", t.titel ?? "Zurück", Theme.gedimmt)
        case .seiteVor: symbol("chevron.right", t.titel ?? seitenText, Theme.cyan)
        case .seiteZurueck: symbol("chevron.left", t.titel ?? seitenText, Theme.cyan)
        case .medien where t.macLautstaerke: lautstaerke(t)
        case .medien:
            let aktion = t.ziel.flatMap(MedienAktion.init)
            symbol(aktion?.symbol ?? "questionmark", t.titel ?? aktion?.name, Theme.text)
        case .kuerzel: symbol("keyboard", t.titel, Theme.violett)
        case .text: symbol("text.cursor", t.titel, Theme.orange)
        case .mehrfach:
            if let a = tastatur.ablauf, a.taste == t {
                beschriftet(t.titel) {
                    Text(a.text).schrift(u, 3.4, .heavy).lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(a.text == "OK" ? Theme.gruen : a.text == "FEHLER" ? .red : Theme.orange)
                }
            } else {
                symbol("square.stack.3d.up.fill", t.titel, Theme.pink)
            }
        case .haGruppe: gruppe(t)
        case .thermostat: thermostat(t)
        case .pause: symbol("pause.circle", t.titel, Theme.gedimmt)
        case .ha: homeAssistant(t)
        case .sq: mischpult(t)
        case .layout: symbol("rectangle.3.group.fill", t.titel, t.ziel == tastatur.aktivesLayout ? Theme.gruen : Theme.blau)
        default: pluginTaste(t)
        }
    }

    /// Lautsprecher des Mac mit Stand; Halten öffnet den Regler.
    private func lautstaerke(_ t: Taste) -> some View {
        let wert = tastatur.ausgabe?.lautstaerke.map { Int(($0 * 100).rounded()) }
        let stumm = tastatur.ausgabe?.stumm == true
        return standTaste(t.titel ?? "Mac", stumm || wert == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", Theme.cyan,
                          wert.map { "\($0) %" } ?? "–")
            .task {
                while !Task.isCancelled {
                    tastatur.ton.auffrischen()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }

    private func standTaste(_ titel: String?, _ zeichen: String, _ farbe: Color, _ wert: String) -> some View {
        beschriftet(titel) {
            VStack(spacing: 0.6 * u) {
                ZeichenBild(zeichen).frame(height: 4.8 * u).foregroundStyle(farbe)
                Text(wert).schrift(u, 2.6, .bold)
            }
        }
    }

    /// Eine Taste, wie ihr Plugin sie beschreibt.
    @ViewBuilder private func pluginTaste(_ t: Taste) -> some View {
        let bild = Plugins.fuer(t.art)?.tasteBild(t.art.rawValue, t.daten)
        if let foto = bild?.bild, let zeilen = bild?.zeilen, !zeilen.isEmpty {
            Color.clear
                .overlay(Image(nsImage: foto).resizable().scaledToFill())
                .overlay(alignment: .bottom) {
                    VStack(spacing: 0) {
                        ForEach(Array(zeilen.enumerated()), id: \.offset) { i, text in
                            Text(text).schrift(u, i == 0 ? 1.7 : 1.4, i == 0 ? .bold : .regular)
                        }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 0.6 * u).padding(.vertical, 0.4 * u)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.65))
                }
                .clipShape(RoundedRectangle(cornerRadius: 2.6 * u))
        } else if let foto = bild?.bild {
            beschriftet(bild?.titel) { Image(nsImage: foto).resizable().scaledToFit() }
        } else if let wert = bild?.wert {
            standTaste(bild?.titel, bild!.symbol, bild!.farbe, wert)
        } else {
            symbol(bild?.symbol ?? "questionmark", t.titel ?? bild?.titel, bild?.farbe ?? Theme.gedimmt)
        }
    }

    private func gruppe(_ t: Taste) -> some View {
        let zustaende = (t.ziele ?? []).map { tastatur.ha.zustaende[$0]?.wert }
        let an = zustaende.filter { $0 == "on" }.count
        let bekannt = zustaende.contains { $0 == "on" || $0 == "off" }
        return beschriftet(t.titel) {
            VStack(spacing: 0.4 * u) {
                ZeichenBild(an > 0 ? "lightbulb.2.fill" : "lightbulb.2").frame(height: 4.4 * u)
                    .foregroundStyle(an > 0 ? Theme.gold : Theme.gedimmt)
                Text(!bekannt ? "–" : an == 0 ? "aus" : an == zustaende.count ? "an" : "\(an)/\(zustaende.count)")
                    .schrift(u, 2.4, .bold)
            }
        }
    }

    private func thermostat(_ t: Taste) -> some View {
        let id = t.ziel ?? ""
        let z = tastatur.ha.zustaende[id]
        let soll = tastatur.solltemperatur(id)
        let heizt = z?.wert != "off" && (soll ?? 0) > (z?.ist ?? 99) + 0.2
        return beschriftet(t.titel) {
            VStack(spacing: 0.3 * u) {
                ZeichenBild(heizt ? "flame.fill" : "thermometer.medium").frame(height: 2.9 * u)
                    .foregroundStyle(heizt ? Theme.orange : Theme.blau)
                Text(z?.wert == "off" ? "aus" : Temperatur.text(soll) + "°").schrift(u, 3.2, .heavy)
                Text("ist " + Temperatur.text(z?.ist) + "°").schrift(u, 1.5).foregroundStyle(Theme.gedimmt)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    @ViewBuilder private func homeAssistant(_ t: Taste) -> some View {
        let id = t.ziel ?? ""
        let bereich = String(id.prefix { $0 != "." })
        let d = tastatur.ha.zustaende[id].flatMap { HAAnzeige(id, $0, darstellung: nil) }
        switch bereich {
        // Szenen, Skripte und Knöpfe haben keinen Zustand, der etwas aussagt.
        case "scene", "script", "button", "input_button":
            let name = bereich == "scene" ? "sparkles" : bereich == "script" ? "play.rectangle.fill" : "hand.tap.fill"
            symbol(name, t.titel, tastatur.ha.verbunden ? Theme.cyan : Theme.gedimmt)
        default:
            if let d, HomeAssistant.dienst(id) != nil {
                symbol(d.symbol, t.titel, Theme.farbe(d.ton))
                    .background(RoundedRectangle(cornerRadius: 2.6 * u).fill(Theme.farbe(d.ton).opacity(d.an ? 0.18 : 0)))
            } else {
                beschriftet(t.titel) {
                    VStack(spacing: 0.4 * u) {
                        if let d {
                            ZeichenBild(d.symbol).frame(height: 4.4 * u).foregroundStyle(Theme.farbe(d.ton))
                            Text(d.text).schrift(u, 2.8, .bold).lineLimit(1).minimumScaleFactor(0.5)
                        } else {
                            Text("–").schrift(u, 4, .bold)
                            Text(tastatur.ha.verbunden ? "nicht verfügbar" : "nicht verbunden")
                                .schrift(u, 1.4).foregroundStyle(Theme.gedimmt)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func mischpult(_ t: Taste) -> some View {
        if let s = t.sq.map(tastatur.sq.aufgeloest) {
            let pegel = s.funktion.hatKanal && s.art.hatPegel
            // Mit Gate rücken die senkrechten Balken über dessen Zeile.
            let gate = pegel && s.kanaele.contains { tastatur.sq.absenktGerade(SQKanal(art: $0.art, nummer: $0.nummer), gate: true) }
            mischpultInhalt(t, s)
                .padding(.bottom, gate ? 2.2 * u : 0)
                .overlay(alignment: .trailing) {
                    if pegel {
                        SQPegelAnzeigen(kanaele: s.kanaele, breite: 0.9 * u)
                            .padding(.top, 2.2 * u).padding(.bottom, gate ? 4.4 * u : 2.2 * u).padding(.trailing, 0.9 * u)
                    }
                }
                .overlay(alignment: .leading) {
                    if pegel {
                        AbsenkungsSpalte(kanaele: s.kanaele, einheiten: [false])
                            .padding(.top, 2.2 * u).padding(.bottom, gate ? 4.4 * u : 2.2 * u).padding(.leading, 0.9 * u)
                    }
                }
                .overlay(alignment: .bottom) {
                    if pegel {
                        SQGateZeile(kanaele: s.kanaele).padding(.horizontal, 1.4 * u).padding(.bottom, 2.2 * u)
                    }
                }
                .overlay(alignment: .bottom) {
                    // Stummschalten zeigt allein diese Linie: grün hörbar, rot stumm.
                    let farbe: Color? = s.funktion == .mute || s.funktion == .softKey || s.funktion == .waehlen
                        ? pultKanal(s).flatMap { tastatur.sq.mute($0) }.map { $0 ? Theme.rot : Theme.gruen } : nil
                    if let farbe {
                        Capsule().fill(farbe).frame(height: 0.9 * u).padding(.horizontal, 2.4 * u).padding(.bottom, 0.7 * u)
                    }
                }
        }
    }

    @ViewBuilder private func mischpultInhalt(_ t: Taste, _ s: SQTaste) -> some View {
            let sq = tastatur.sq
            let an = sq.verbunden
            let titel = t.titel ?? (s.gewaehlt == true ? sq.wahlTitel : nil) ?? (s.funktion.hatKanal ? sq.name(s) : nil)
            switch s.funktion {
            case .fx:
                let code = sq.fxTyp(s.nr - 1)
                wert(t.titel ?? code.map(SQFX.typName) ?? "FX-Gerät", "FX \(s.nr)", Theme.violett, an)
            case .waehlen:
                let ist = sq.istGewaehlt(s)
                wert(titel, ist ? "★ SEL" : "SEL", ist ? Theme.cyan : Theme.gedimmt, an, klein: true)
                    .overlay(RoundedRectangle(cornerRadius: 2.6 * u).strokeBorder(ist ? Theme.cyan : .clear, lineWidth: 3))
            case .sends:
                let ist = sq.ansicht.ziel == s.nr
                let mix = SQAnsichtTaste(art: .mix, nummer: s.nr).bezeichnung
                let name = s.nr > 0 && an ? sq.zielName(s.nr) : ""
                wert(t.titel ?? (name.isEmpty ? mix : name), ist ? "★ " + mix : mix, ist ? SQAnsicht.farbe(s.nr) : Theme.gedimmt, an, klein: true)
                    .overlay(RoundedRectangle(cornerRadius: 2.6 * u).strokeBorder(ist ? SQAnsicht.farbe(s.nr) : .clear, lineWidth: 3))
            case .mute:
                wert(titel, "MUTE", an ? Theme.text.opacity(0.75) : Theme.gedimmt.opacity(0.5), an, klein: true)
            case .lauter, .leiser, .pegelSetzen, .pegel:
                let zeichen = s.funktion == .lauter ? "+ " : s.funktion == .leiser ? "− " : s.funktion == .pegelSetzen ? "→ " : ""
                let oben = zeichen + (titel ?? "") + (s.kanal.aux > 0 ? " › " + sq.name(.aux, s.kanal.aux) : "")
                let jetzt = sq.pegel(s.kanal).map(SQPegel.text) ?? "–"
                let ziel = s.funktion == .pegelSetzen ? SQPegel.text(SQPegel.wert(s.db)) : jetzt
                wert(oben, ziel, s.funktion == .pegel ? Theme.cyan : Theme.text, an)
            case .szene:
                wert(t.titel ?? sq.szenen[s.nr] ?? "Szene", "\(s.nr)", sq.szene == s.nr ? Theme.gruen : Theme.violett, an)
            case .softKey:
                // Name und Zustand kommen aus der Belegung am Pult.
                let k = sq.softKeyBelegung(s.nr)
                let stumm = k?.mute.flatMap { sq.mute($0) }
                let tempo = k?.tempo == true ? sq.tempo.map { "\(Int((60000 / Double($0)).rounded())) BPM" } : nil
                wert(t.titel ?? (k.map { $0.typ == 0 ? "SoftKey \(s.nr)" : $0.mute.map { sq.name($0.art, $0.nummer) } ?? $0.titel } ?? "SoftKey"),
                     tempo ?? (stumm != nil ? "MUTE" : "\(s.nr)"), stumm != nil ? Theme.text.opacity(0.75) : Theme.orange, an, klein: tempo != nil || stumm != nil)
            case .tempo:
                wert(t.titel ?? "Tap Tempo", sq.tempo.map { "\(Int((60000 / Double($0)).rounded())) BPM" } ?? "–", Theme.pink, an, klein: true)
            case .usb:
                let namen = ["backward.end.fill", "stop.fill", "playpause.fill", "record.circle", "forward.end.fill"]
                // Zustand des Players bzw. Recorders, den diese Taste bedient.
                let nimmtAuf = [2, 3].contains(sq.usbZustand[s.multitrack ? 0x18 : 0x13])
                let laeuft = sq.usbZustand[s.multitrack ? 0x17 : 0x12] == 3
                let scharf = s.multitrack && sq.usbScharf
                let farbe = s.befehl == 3 ? (nimmtAuf ? Theme.rot : scharf ? Theme.orange : Theme.gedimmt) : (laeuft && s.befehl == 2 ? Theme.gruen : Theme.text)
                symbol(namen[min(max(s.befehl, 0), 4)], t.titel ?? (!an ? "nicht verbunden" : s.multitrack ? "Multitrack" : "SQ-Player"), farbe)
            }
    }

    /// Name oben, großer Wert darunter; ohne Verbindung steht das dabei.
    /// Der Kanal ist die Hauptsache; `klein` für Wörter wie „MUTE“, groß nur für Zahlen.
    private func wert(_ titel: String?, _ gross: String, _ farbe: Color, _ verbunden: Bool, klein: Bool = false) -> some View {
        VStack(spacing: 0.8 * u) {
            // Lange Namen (Stereo-Paare) brechen um, statt abgeschnitten zu werden.
            Text(titel ?? "").schrift(u, 3, .heavy).lineLimit((titel?.count ?? 0) > 9 ? 2 : 1).multilineTextAlignment(.center)
            Text(gross).schrift(u, klein ? 2.1 : 3, .bold).foregroundStyle(farbe)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        // Seitlich Platz für Pegel und Kompressor.
        .padding(.vertical, 1.3 * u).padding(.horizontal, 3.2 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var seitenText: String { "\(tastatur.seite + 1) / \(tastatur.seitenzahl)" }

    private func symbol(_ name: String, _ titel: String?, _ farbe: Color) -> some View {
        beschriftet(titel) {
            ZeichenBild(name).padding(1.4 * u).foregroundStyle(farbe)
        }
    }

    private func beschriftet(_ titel: String?, @ViewBuilder _ bild: () -> some View) -> some View {
        VStack(spacing: 0.4 * u) {
            bild().frame(maxWidth: .infinity, maxHeight: .infinity)
            if let titel, !titel.isEmpty {
                Text(titel).schrift(u, 1.8).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(1.3 * u)
    }

}

/// Was auf eine Taste fallen kann: eine andere Taste oder eine Datei bzw. Adresse.
private enum DropInhalt: Transferable {
    case taste(Int)
    case adresse(URL)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in DropInhalt.adresse(url) })
        ProxyRepresentation(importing: { (text: String) in
            guard let platz = Int(text.replacingOccurrences(of: "touchdeck-taste:", with: "")),
                  text.hasPrefix("touchdeck-taste:") else { throw CocoaError(.featureUnsupported) }
            return DropInhalt.taste(platz)
        })
    }
}

/// Welche Taste gerade verschoben wird und wo sie ist.
@MainActor @Observable
final class TastenZug {
    static let raum = "tastenfeld"
    var von: Int?
    var ort = CGPoint.zero
}
