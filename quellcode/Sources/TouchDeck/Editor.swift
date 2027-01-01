import AppKit
import Observation
import SwiftUI

/// Bearbeiten der Layouts: Bausteine hinzufügen, verschieben, vergrößern und einstellen.
@MainActor @Observable
final class LayoutEditor {
    /// Bearbeitungsmodus: Geräte sind gesperrt, alles lässt sich einrichten.
    private(set) var aktiv = false {
        didSet {
            guard aktiv != oldValue else { return }
            Sperre.aktiv = aktiv
            store.bearbeitet = aktiv
            gewechselt(aktiv)
        }
    }
    /// Ausgewählter Baustein; `nil`: das Layout.
    private(set) var gewaehlt: String?
    /// Ausgewählter Tastenplatz im gewählten Tastenfeld.
    var platz: Int?
    /// Das Panel zeigt die Ebene „App“.
    private(set) var app = false
    /// Kopierte Taste oder kopiertes Modul.
    var ablage: Bibliothekseintrag?
    /// Wohin der gezogene Baustein fallen würde.
    var vorschau: (baustein: Baustein, passt: Bool)?
    private(set) var schritte: [Config] = []
    private(set) var wiederholbar: [Config] = []
    @ObservationIgnored private var ausgang: Config?
    /// Aufeinanderfolgende Eingaben mit gleicher Kennung sind ein Schritt.
    @ObservationIgnored var sammeln: String?
    @ObservationIgnored private var gesammelt: (kennung: String, um: Date)?
    @ObservationIgnored private var stellt = false
    @ObservationIgnored weak var tastatur: Tastatur?
    /// Das Fenster nimmt nur beim Bearbeiten Eingaben an.
    @ObservationIgnored var gewechselt: (Bool) -> Void = { _ in }
    /// Nimmt einem Textfeld den Fokus, damit „Entfernen“ wieder den Baustein trifft.
    @ObservationIgnored var auswahlGewechselt: () -> Void = {}

    /// Taste „Entfernen“: leert den gewählten Tastenplatz, sonst verschwindet der gewählte Baustein.
    func entfernenTaste() -> Bool {
        guard aktiv, !app else { return false }
        if let platz, let tastatur { tastatur.entfernen(platz) }
        else if let baustein { entfernen(baustein); auswaehlen(nil) }
        else { return false }
        return true
    }

    @ObservationIgnored let store: ConfigStore

    init(store: ConfigStore) {
        self.store = store
        store.protokoll = { [weak self] vorher, nachher in self?.merken(vorher, nachher) }
        store.vonAussen = { [weak self] in
            self?.schritte = []
            self?.wiederholbar = []
        }
    }

    var layout: Layout { store.config.layout }
    var layouts: [Layout] { store.config.layouts }
    var baustein: Baustein? { layout.bausteine.first { $0.id == gewaehlt } }

    // MARK: Modus

    func beginnen(_ baustein: String? = nil, platz: Int? = nil, app: Bool = false) {
        guard !aktiv else { return auswaehlen(baustein, platz: platz, app: app) }
        if let tastatur, tastatur.ablauf != nil {
            if Dialog.fragen("Gerade läuft eine Sequenz.", knopf: "Zu Ende laufen lassen", sonst: "Sequenz abbrechen") {
                Task {
                    while tastatur.ablauf != nil { try? await Task.sleep(for: .milliseconds(200)) }
                    beginnen(baustein, platz: platz, app: app)
                }
                return
            }
            tastatur.ablaufAbbrechen()
        }
        tastatur?.reglerSchliessen()
        tastatur?.fenster.schliessen()
        ausgang = store.config
        try? store.sichern(nach: store.datei.deletingLastPathComponent().appending(path: "config-vor-bearbeiten.json"))
        schritte = []
        wiederholbar = []
        gesammelt = nil
        aktiv = true
        auswaehlen(baustein, platz: platz, app: app)
    }

    /// Die Einstellungen zeigen dazu den Einstieg für neue Nutzer.
    var einrichtung = false

    func fertig() {
        einrichtung = false
        aktiv = false
        auswaehlen(nil)
        ausgang = nil
        schritte = []
        wiederholbar = []
    }

    /// Zurück zum Stand beim Betreten.
    func verwerfen() {
        if let ausgang, unterschied(ausgang, store.config) {
            guard Dialog.fragen("Alle Änderungen seit Beginn verwerfen?", knopf: "Verwerfen") else { return }
            anwenden(ausgang)
        }
        fertig()
    }

    func auswaehlen(_ baustein: String?, platz: Int? = nil, app: Bool = false) {
        self.app = app
        if gewaehlt != baustein { auswahlGewechselt() }
        gewaehlt = baustein
        self.platz = platz
    }

    /// Übernimmt die neue Lage nur, wenn dort Platz ist.
    func setzen(_ b: Baustein) {
        guard let neu = layout.mit(b) else { return }
        let grund = store.config.grundLayout
        for fest in neu.bausteine where fest.alle == true {
            let alt = layout.bausteine.first { $0.id == fest.id }
            guard alt.map({ ($0.x, $0.y, $0.w, $0.h) != (fest.x, fest.y, fest.w, fest.h) }) == true else { continue }
            let seiten = grund.verdeckt(fest)
            if !seiten.isEmpty { return melden(seiten) }
        }
        aendern { c in c.layoutAendern { $0 = neu } }
    }

    private func melden(_ seiten: [Int]) {
        let liste = seiten.map(String.init).joined(separator: ", ")
        Dialog.nachher { Dialog.melden("Dort steht auf Seite \(liste) schon etwas. Erst dort Platz schaffen.") }
    }

    /// Baustein auf allen Seiten zeigen oder wieder nur auf dieser.
    func aufAllenSeiten(_ id: String, _ an: Bool) {
        guard var b = layout.bausteine.first(where: { $0.id == id }) else { return }
        let grund = store.config.grundLayout
        if an {
            let seiten = grund.verdeckt(b)
            if !seiten.isEmpty { return melden(seiten) }
            let erste = grund.alleSeiten[0].tasten
            if b.kachel.typ == .tasten, seite > 0, !grund.festeTasten, !erste.isEmpty, erste != store.config.tasten.first,
               !Dialog.fragen("Die Tasten dieser Seite gelten dann überall und ersetzen die Tasten von Seite 1.", knopf: "Ersetzen") { return }
        }
        b.alle = an ? true : nil
        aendern { c in
            c.layoutAendern { l in
                if let i = l.bausteine.firstIndex(where: { $0.id == id }) { l.bausteine[i] = b }
            }
        }
    }

    private func aendern(_ block: (inout Config) -> Void) {
        store.aendern(block)
    }

    // MARK: Rückgängig

    /// Verbindungen und Schalter gehören nicht dazu.
    private func unterschied(_ a: Config, _ b: Config) -> Bool {
        a.layouts != b.layouts || a.vorlagen != b.vorlagen
    }

    private func merken(_ vorher: Config, _ nachher: Config) {
        let kennung = sammeln
        sammeln = nil
        guard aktiv, !stellt, unterschied(vorher, nachher) else { return }
        wiederholbar = []
        let weiter = kennung != nil && kennung == gesammelt?.kennung && Date().timeIntervalSince(gesammelt!.um) < 1.5
        gesammelt = kennung.map { ($0, Date()) }
        if !weiter { schritte = (schritte + [vorher]).suffix(50) }
    }

    private func anwenden(_ stand: Config) {
        stellt = true
        store.aendern {
            $0.layouts = stand.layouts
            $0.vorlagen = stand.vorlagen
            $0.aktivesLayout = stand.aktivesLayout
        }
        stellt = false
        gesammelt = nil
        platz = nil
    }

    func rueckgaengig() {
        guard let alt = schritte.popLast() else { return }
        wiederholbar.append(store.config)
        anwenden(alt)
    }

    func wiederholen() {
        guard let neu = wiederholbar.popLast() else { return }
        schritte.append(store.config)
        anwenden(neu)
    }

    /// Kopie auf den nächsten freien Platz; bei SQ-Bausteinen mit dem nächsten Kanal.
    func verdoppeln(_ b: Baustein) {
        var kachel = b.kachel
        if let s = kachel.sq {
            if kachel.typ == .sqFader { kachel.sq?.nummer = min(s.nummer + 1, s.art.anzahl) }
            kachel.titel = nil
        }
        let rechts = Baustein(x: b.x + b.w, y: b.y, w: b.w, h: b.h, kachel: kachel)
        guard let neu = layout.frei(rechts) ? rechts : layout.platz(fuer: kachel, w: b.w, h: b.h) else {
            return Dialog.melden("Kein freier Platz. Erst einen Baustein kleiner machen oder entfernen.")
        }
        aendern { c in c.layoutAendern { $0.bausteine.append(neu) } }
        auswaehlen(neu.id)
    }

    /// Ersetzt das Layout durch Meterbridge, Ansichtstasten und Kanalzüge.
    func kanalzuege() {
        guard let text = Dialog.text("Meterbridge und Kanalzüge", "Eingänge von–bis, z. B. 1-16. Ersetzt die Bausteine dieses Layouts.", "1-16") else { return }
        let zahlen = text.split { !$0.isNumber }.compactMap { Int($0) }
        guard let erste = zahlen.first, (1...48).contains(erste) else { return Dialog.melden("Bitte so eingeben: 1-16") }
        let letzte = min(max(zahlen.count > 1 ? zahlen[1] : erste, erste), 48)
        let zuege = Raster.kanalzuege(erste, letzte - erste + 1)
        aendern { c in
            c.layoutAendern { l in
                let quer = Layout(name: l.name, bausteine: zuege)
                let fest = l.bausteine.filter { $0.alle == true }
                l.bausteine = fest + (l.istHochkant ? quer.mitFormat(Layout.hochkant) : quer).bausteine
                    .filter { neu in !fest.contains { $0.ueberlappt(neu) } }
            }
        }
    }

    private static let eingebaut: [(name: String, w: Int, h: Int, kachel: Kachel)] = [
        ("Tastenfeld", 14, 20, Kachel(typ: .tasten)),
        ("Tastenreihe", 14, 4, Kachel(typ: .tasten, tastenZeilen: 1, tastenAb: 5)),
        ("Einzeltaste", 3, 4, Kachel(typ: .einzeltaste)),
        ("SQ-Faderbank (16 Kanäle)", 24, 13, Kachel(typ: .sqBank, sq: SQRegler(bereiche: [SQBereich(von: 1, bis: 16)]))),
        ("SQ-Kachel", 4, 5, Kachel(typ: .sqKachel, sq: SQRegler())),
        ("SQ-Kanalzug", 2, 13, Kachel(typ: .sqFader, sq: SQRegler())),
        ("SQ-Meterbridge", 18, 7, Kachel(typ: .sqBridge, sq: SQRegler())),
        ("SQ-Mix & Layer", 8, 9, Kachel(typ: .sqAnsicht, sq: SQRegler())),
        ("SQ-FX-Wähltasten", 12, 5, Kachel(typ: .sqFXWahl)),
        ("SQ-FX-Gerät", 18, 9, Kachel(typ: .sqFX)),
        ("SQ-SoftKeys", 12, 6, Kachel(typ: .sqSoftKeys)),
        ("SQ-Szenen", 12, 6, Kachel(typ: .sqSzenen)),
        ("SQ-Player", 8, 5, Kachel(typ: .sqPlayer)),
        ("SQ-Multitrack", 8, 5, Kachel(typ: .sqMehrspur)),
        ("Messwert", 4, 5, Kachel(typ: .sensor, titel: "CPU", haupt: "cpu.last", zweit: "cpu.temperatur", farbe: "cyan")),
        ("Speicher", 4, 5, Kachel(typ: .laufwerke, titel: "Speicher", laufwerke: ["/"])),
        ("Wetter", 24, 10, Kachel(typ: .wetter)),
        ("Home Assistant", 4, 5, Kachel(typ: .haWert)),
        ("Uhr", 4, 5, Kachel(typ: .uhr, titel: "Uhr")),
        ("Akkustände", 8, 6, Kachel(typ: .akku)),
        ("Lautstärke", 12, 10, Kachel(typ: .ton)),
        ("Zwischenablage", 8, 9, Kachel(typ: .zwischenablage)),
        ("Programme (Last)", 8, 9, Kachel(typ: .programme)),
        ("Time Machine", 8, 9, Kachel(typ: .timemachine)),
        ("Downloads", 8, 9, Kachel(typ: .downloads)),
        ("Regenradar", 8, 6, Kachel(typ: .regenradar)),
        ("Luft und Pollen", 6, 9, Kachel(typ: .luft)),
        ("Spotify (Player und Bibliothek)", 18, 11, Kachel(typ: .spotify)),
    ]

    /// Die eingebauten Arten und die der Plugins.
    static var arten: [(name: String, w: Int, h: Int, kachel: Kachel)] {
        eingebaut + Verzeichnis.arten.map { ($0.name, $0.breite, $0.hoehe, Kachel(typ: Kachel.Typ($0.typ), titel: $0.titel)) }
    }

    /// Legt den Baustein auf den nächsten freien Platz, notfalls durch Verkleinern eines anderen.
    @discardableResult func neuerBaustein(_ kachel: Kachel, w: Int, h: Int) -> Bool {
        if let neu = layout.platz(fuer: kachel, w: w, h: h) {
            aendern { c in c.layoutAendern { $0.bausteine.append(neu) } }
            auswaehlen(neu.id)
            return true
        }
        guard let mit = layout.mitPlatz(fuer: kachel, w: w, h: h) else {
            Dialog.melden("Kein Platz. Erst einen Baustein kleiner machen oder entfernen.")
            return false
        }
        let was = mit.verkleinert.kachel.titel ?? Self.name(mit.verkleinert.kachel)
        guard Dialog.fragen("Kein freier Platz. „\(was)“ verkleinern?", knopf: "Verkleinern") else { return false }
        aendern { c in c.layoutAendern { $0 = mit.layout } }
        // Der neue Baustein steht im verkleinerten Layout hinten.
        auswaehlen(mit.layout.bausteine.last?.id)
        return true
    }

    func hinzufuegen(_ art: Int) {
        let a = Self.arten[art]
        var kachel = a.kachel
        // Der nächste noch nicht belegte Eingang.
        if kachel.typ == .sqFader {
            let belegt = Set(layout.bausteine.compactMap { $0.kachel.sq }.filter { $0.art == .input }.map(\.nummer))
            kachel.sq?.nummer = (1...48).first { !belegt.contains($0) } ?? 1
        }
        neuerBaustein(kachel, w: a.w, h: a.h)
    }

    func entfernen(_ b: Baustein) {
        aendern { c in c.layoutAendern { $0.bausteine.removeAll { $0.id == b.id } } }
    }

    /// Layer-Wechsel direkt in der Meterbridge.
    func layerSetzen(_ id: String, abschnitt: Int, ebene: Int) {
        guard var b = layout.bausteine.first(where: { $0.id == id }),
              var regler = Optional(b.kachel.sq ?? SQRegler()), regler.bereiche.indices.contains(abschnitt) else { return }
        regler.bereiche[abschnitt].ebene = ebene
        b.kachel.sq = regler
        setzen(b)
    }

    /// Alle Abschnitte einer Meterbridge ändern.
    func bruecke(_ id: String, _ block: (inout [SQBereich]) -> Void) {
        bankAendern(id) { block(&$0.bereiche) }
    }

    /// Stellt einen Abschnitt auf eigene Auswahl um; ohne frühere Wahl mit dem, was er gerade zeigt.
    func einzeln(_ id: String, abschnitt: Int, sq: SQ) {
        bruecke(id) { bereiche in
            guard bereiche.indices.contains(abschnitt) else { return }
            if bereiche[abschnitt].wahl == nil {
                bereiche[abschnitt].wahl = bereiche[abschnitt].kanaele(sq).filter(\.hatSignal).map { SQPlatz($0) }
            }
            bereiche[abschnitt].ebene = nil
        }
    }

    // MARK: Vorlagen

    var vorlagen: [Layout] { store.config.vorlagen }

    func vorlageSichern() {
        guard let name = Dialog.text("Als Vorlage sichern", "Name; eine gleichnamige Vorlage wird ersetzt.", layout.name), !name.isEmpty else { return }
        var v = store.config.grundLayout
        v.id = UUID().uuidString
        v.name = name
        aendern { c in
            c.vorlagen.removeAll { $0.name == name }
            c.vorlagen.append(v)
        }
    }

    /// Neues Layout aus einer Vorlage (ohne Vorlage: leer), mit eigenem Namen.
    func neu(aus vorlage: Layout?) {
        guard let name = Dialog.text("Neues Layout", "Name", vorlage?.name), !name.isEmpty else { return }
        var l = Layout(name: name)
        l.tasten = store.config.tasten
        if let vorlage { l.uebernehmen(vorlage) }
        aendern {
            $0.layouts.append(l)
            $0.aktivesLayout = l.id
        }
        beginnen()
    }

    /// Der jetzige Stand unter einem Namen; danach wird dort weitergearbeitet. Das bisherige Layout bleibt.
    func speichernUnter() {
        guard let name = Dialog.text("Layout speichern unter", "Name", layout.name), !name.isEmpty else { return }
        let stand = store.config.grundLayout
        if let da = layouts.first(where: { $0.name == name }) {
            if da.id == stand.id { return Dialog.melden("Änderungen an „\(name)“ sind schon gespeichert.") }
            guard Dialog.fragen("„\(name)“ gibt es schon. Ersetzen?", knopf: "Ersetzen") else { return }
            aendern { c in
                if let i = c.layouts.firstIndex(where: { $0.id == da.id }) { c.layouts[i].uebernehmen(stand) }
                c.aktivesLayout = da.id
            }
        } else {
            var neu = Layout(name: name)
            neu.uebernehmen(stand)
            aendern {
                $0.layouts.append(neu)
                $0.aktivesLayout = neu.id
            }
        }
    }

    func vorlageUmbenennen(_ v: Layout) {
        guard let name = Dialog.text("Vorlage umbenennen", "Name", v.name), !name.isEmpty else { return }
        aendern { c in
            if let i = c.vorlagen.firstIndex(where: { $0.id == v.id }) { c.vorlagen[i].name = name }
        }
    }

    func vorlageUeberschreiben(_ v: Layout) {
        guard Dialog.fragen("Vorlage „\(v.name)“ durch den Stand von „\(layout.name)“ ersetzen?", knopf: "Ersetzen") else { return }
        let stand = store.config.grundLayout
        aendern { c in
            if let i = c.vorlagen.firstIndex(where: { $0.id == v.id }) { c.vorlagen[i].uebernehmen(stand) }
        }
    }

    func vorlageEntfernen(_ v: Layout) {
        guard Dialog.bestaetigen("Vorlage „\(v.name)“ löschen?") else { return }
        aendern { c in c.vorlagen.removeAll { $0.id == v.id } }
    }

    // MARK: Layouts

    func waehlen(_ id: String) {
        store.aendern { $0.aktivesLayout = id }
    }

    func umbenennen() {
        guard let name = Dialog.text("Layout umbenennen", "Name", layout.name), !name.isEmpty else { return }
        aendern { c in c.layoutAendern { $0.name = name } }
    }

    func loeschen() {
        guard layouts.count > 1, Dialog.bestaetigen("Layout „\(layout.name)“ entfernen?") else { return }
        let id = layout.id
        aendern {
            $0.layouts.removeAll { $0.id == id }
            $0.aktivesLayout = $0.layouts.first?.id ?? ""
        }
    }

    func ohnePultWaehlen(_ id: String?) {
        aendern { c in c.layoutAendern { $0.ohnePult = id } }
    }

    func formatWaehlen(_ format: String) {
        aendern { c in c.grundAendern { $0 = $0.mitFormat(format == "8:3" ? nil : format) } }
    }
}

/// Gliederung von „+ Neu“: erst das Allgemeine, dann je Modul in der Reihenfolge der Moduleinstellungen.
enum Kachelgruppe: Hashable {
    case tasten, alltag, mac, draussen
    case modul(Modul)

    static let allgemein: [Kachelgruppe] = [.tasten, .alltag, .mac, .draussen]
    static var alle: [Kachelgruppe] { allgemein + Modul.allCases.map(Kachelgruppe.modul) }

    var name: String {
        switch self {
        case .tasten: "Tasten"
        case .alltag: "Alltag"
        case .mac: "Mac"
        case .draussen: "Wetter und draußen"
        case .modul(.sq): "Mischpult"
        case let .modul(m): m.name
        }
    }
}

extension Kachel.Typ {
    var gruppe: Kachelgruppe {
        if let g = Verzeichnis.kachel(self)?.gruppe {
            return switch g {
            case .alltag: .alltag
            case .mac: .mac
            case .draussen: .draussen
            }
        }
        if let modul = Modul(self) { return .modul(modul) }
        return switch self {
        case .tasten, .einzeltaste: .tasten
        case .uhr, .timer, .countdown: .alltag
        case .wetter, .regenradar, .luft, .abfahrten: .draussen
        default: .mac
        }
    }
}

/// Die Bausteine eines Layouts im Raster, im Bearbeiten-Modus verschiebbar.
struct RasterView: View {
    @Environment(\.u) private var u
    @Environment(LayoutEditor.self) private var editor
    @Environment(SQZuweisung.self) private var zuweisung

    @Environment(SQFenster.self) private var fenster
    @Environment(ConfigStore.self) private var store

    /// Fenster für EQ, Gate, Comp und FX: über alles, oder oben an der Stelle der Meterbridge. Passt immer auf den Schirm.
    private func popup(_ groesse: CGSize, _ zelle: CGSize, _ rand: CGFloat) -> some View {
        let bausteine = store.gezeigt.bausteine
        // Oben bleibt ein Tastenfeld rechts bedienbar.
        let tasten = bausteine.first { $0.kachel.typ == .tasten && $0.x >= 8 }
        let breite = fenster.oben ? tasten.map { CGFloat($0.x) * zelle.width } ?? groesse.width - 2 * rand : groesse.width - 2 * rand
        let bruecke = bausteine.first { $0.kachel.typ == .sqBridge }.map { CGFloat($0.y + $0.h) * zelle.height } ?? 0
        let hoehe = fenster.oben ? min(max(bruecke, 52 * u), groesse.height - 2 * rand) : groesse.height - 2 * rand
        return SQPopup()
            // Hochkant nicht über die ganze Höhe ziehen.
            .frame(width: breite, height: store.gezeigt.istHochkant ? min(hoehe, 100 * u) : hoehe)
            .offset(x: rand, y: rand)
            .zIndex(3)
    }

    var body: some View {
        GeometryReader { g in
            let layout = store.gezeigt
            let rand = 1.2 * u
            let zelle = CGSize(width: (g.size.width - 2 * rand) / CGFloat(layout.spalten),
                               height: (g.size.height - 2 * rand) / CGFloat(layout.zeilen))
            ZStack(alignment: .topLeading) {
                if !editor.aktiv {
                    Color.clear.contentShape(Rectangle()).modifier(Seitenwischen())
                }
                if editor.aktiv {
                    // Tipp neben die Bausteine wählt das Layout.
                    Color.clear.contentShape(Rectangle()).onTapGesture { editor.auswaehlen(nil) }
                    Canvas { ctx, _ in
                        for x in 0...layout.spalten {
                            for y in 0...layout.zeilen {
                                ctx.fill(Path(ellipseIn: CGRect(x: rand + CGFloat(x) * zelle.width - 1.5,
                                                                y: rand + CGFloat(y) * zelle.height - 1.5, width: 3, height: 3)),
                                         with: .color(.white.opacity(0.35)))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }
                if let v = editor.vorschau {
                    RoundedRectangle(cornerRadius: 2 * u)
                        .fill((v.passt ? Theme.gruen : Theme.rot).opacity(0.3))
                        .frame(width: CGFloat(v.baustein.w) * zelle.width, height: CGFloat(v.baustein.h) * zelle.height)
                        .offset(x: rand + CGFloat(v.baustein.x) * zelle.width, y: rand + CGFloat(v.baustein.y) * zelle.height)
                }
                ForEach(layout.bausteine) { b in
                    BausteinView(baustein: b, zelle: zelle)
                        .offset(x: rand + CGFloat(b.x) * zelle.width, y: rand + CGFloat(b.y) * zelle.height)
                }
                if !editor.aktiv && fenster.offen {
                    popup(g.size, zelle, rand)
                }
                if editor.aktiv, let b = layout.bausteine.first(where: { $0.id == zuweisung.bruecke }) {
                    // Auf der anderen Seite der Meterbridge, damit man das Ergebnis sieht.
                    let oben = CGFloat(b.y) * zelle.height, unten = CGFloat(b.y + b.h) * zelle.height
                    let ganz = g.size.height - 2 * rand
                    let darunter = ganz - unten >= oben
                    let hoehe = min(max(darunter ? ganz - unten : oben, 56 * u), ganz)
                    BrueckenFeld(baustein: b)
                        .frame(width: g.size.width - 2 * rand, height: hoehe)
                        .offset(x: rand, y: darunter ? rand + ganz - hoehe : rand)
                        .zIndex(2)
                }
                if editor.aktiv, let bank = layout.bausteine.first(where: { $0.id == zuweisung.bank }) {
                    ZuweisFeld(bank: bank)
                        .frame(width: g.size.width - 2 * rand,
                               height: max(CGFloat(bank.y) * zelle.height - 0.8 * u, 34 * u))
                        .offset(x: rand, y: rand)
                        .zIndex(2)
                }
            }
            // Auf einer anderen Seite gibt es die Auswahl nicht mehr.
            .onChange(of: store.config.aktiveSeite) { if editor.aktiv { editor.auswaehlen(nil) } }
            .onChange(of: editor.gewaehlt) { zuweisungBeenden() }
            .onChange(of: editor.aktiv) { zuweisungBeenden() }
        }
    }

    private func zuweisungBeenden() {
        zuweisung.bank = nil
        zuweisung.bruecke = nil
    }
}

private struct BausteinView: View {
    @Environment(\.u) private var u
    @Environment(LayoutEditor.self) private var editor
    var baustein: Baustein
    var zelle: CGSize
    @State private var schieben = CGSize.zero
    @State private var ziehen = CGSize.zero

    var body: some View {
        let breite = max(CGFloat(baustein.w) * zelle.width + ziehen.width - 1.6 * u, zelle.width)
        let hoehe = max(CGFloat(baustein.h) * zelle.height + ziehen.height - 1.6 * u, zelle.height)
        KachelView(kachel: baustein.kachel)
            .environment(\.bausteinID, baustein.id)
            .frame(width: breite, height: hoehe)
            .contentShape(Rectangle())
            .modifier(Seitenwischen(an: baustein.kachel.typ.wischbar && !editor.aktiv))
            // Beim Bearbeiten reagiert nur, was sich im Baustein selbst einrichten lässt.
            .allowsHitTesting(!editor.aktiv || innen)
            .overlay { if editor.aktiv { griffe } }
            .contextMenu {
                if !editor.aktiv { Button("Bearbeiten …") { editor.beginnen(baustein.id) } }
            }
            .padding(0.8 * u)
            .offset(schieben)
            .zIndex(schieben == .zero && ziehen == .zero ? 0 : 1)
    }

    private var ausgewaehlt: Bool { editor.gewaehlt == baustein.id }

    /// Tasten immer; Kanalzüge und Abschnitte erst, wenn der Baustein gewählt ist.
    private var innen: Bool {
        switch baustein.kachel.typ {
        case .tasten, .einzeltaste: true
        case .sqBank, .sqBridge: ausgewaehlt
        default: false
        }
    }

    private var verschieben: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { d in
                schieben = d.translation
                zeigen(verschoben(d.translation))
            }
            .onEnded { d in
                let b = verschoben(d.translation)
                schieben = .zero
                editor.vorschau = nil
                editor.setzen(b)
                editor.auswaehlen(baustein.id)
            }
    }

    private var griffe: some View {
        let form = RoundedRectangle(cornerRadius: 2.6 * u)
        return ZStack {
            if !innen { form.fill(Color.black.opacity(ausgewaehlt ? 0.15 : 0.35)) }
            form.strokeBorder(Theme.cyan, style: StrokeStyle(lineWidth: ausgewaehlt ? 4 : 1.5, dash: ausgewaehlt ? [] : [6, 4]))
                .allowsHitTesting(false)
            if !innen {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { editor.auswaehlen(baustein.id) }
                    .gesture(verschieben)
            }
        }
        // Was innen bedient wird, lässt sich nur an diesem Griff verschieben.
        .overlay(alignment: baustein.kachel.typ == .tasten ? .top : .bottom) {
            if innen {
                zeichen("arrow.up.and.down.and.arrow.left.and.right")
                    .onTapGesture { editor.auswaehlen(baustein.id) }
                    .gesture(verschieben)
            }
        }
        .overlay(alignment: .topLeading) {
            if baustein.alle == true {
                Text("alle Seiten").schrift(u, 1.5, .bold).foregroundStyle(.black)
                    .padding(.horizontal, u).padding(.vertical, 0.3 * u)
                    .background(Capsule().fill(Theme.orange))
                    .padding(0.6 * u)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            zeichen("arrow.up.left.and.arrow.down.right")
                .gesture(DragGesture(coordinateSpace: .global)
                    .onChanged { d in
                        ziehen = d.translation
                        zeigen(vergroessert(d.translation))
                    }
                    .onEnded { d in
                        let b = vergroessert(d.translation)
                        ziehen = .zero
                        editor.vorschau = nil
                        editor.setzen(b)
                        editor.auswaehlen(baustein.id)
                    })
        }
    }

    private func verschoben(_ weg: CGSize) -> Baustein {
        var b = baustein
        b.x = min(max(b.x + Int((weg.width / zelle.width).rounded()), 0), editor.layout.spalten - b.w)
        b.y = min(max(b.y + Int((weg.height / zelle.height).rounded()), 0), editor.layout.zeilen - b.h)
        return b
    }

    private func vergroessert(_ weg: CGSize) -> Baustein {
        var b = baustein
        b.w = min(max(b.w + Int((weg.width / zelle.width).rounded()), Raster.kleinste), editor.layout.spalten - b.x)
        b.h = min(max(b.h + Int((weg.height / zelle.height).rounded()), Raster.kleinste), editor.layout.zeilen - b.y)
        return b
    }

    private func zeigen(_ b: Baustein) {
        editor.vorschau = (b, editor.layout.mit(b) != nil)
    }

    private func zeichen(_ name: String) -> some View {
        Image(systemName: name).schrift(u, 2.4, .bold)
            .frame(width: 5 * u, height: 5 * u)
            .background(Circle().fill(Theme.cyan))
            .foregroundStyle(.black)
            .contentShape(Circle())
            .padding(0.4 * u)
    }

}

/// Leiste über der Oberfläche im Bearbeitungsmodus.
struct EditorLeiste: View {
    @Environment(\.u) private var u
    @Environment(LayoutEditor.self) private var editor

    /// Ein einzelner Eintrag steht ohne Untermenü da.
    @ViewBuilder private func gruppenmenue(_ gruppe: Kachelgruppe) -> some View {
        let wahl = LayoutEditor.arten.indices.filter {
            let typ = LayoutEditor.arten[$0].kachel.typ
            return typ.gruppe == gruppe && editor.store.config.angebot(typ)
        }
        if wahl.count == 1, let i = wahl.first {
            Button(LayoutEditor.arten[i].name) { editor.hinzufuegen(i) }
        } else if !wahl.isEmpty {
            Menu(gruppe.name) {
                ForEach(wahl, id: \.self) { i in Button(LayoutEditor.arten[i].name) { editor.hinzufuegen(i) } }
            }
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill").foregroundStyle(Theme.orange).help("Bearbeiten – Geräte gesperrt")
                .accessibilityLabel("Geräte gesperrt")
                Menu("+ Neu") {
                    ForEach(Kachelgruppe.allgemein, id: \.self, content: gruppenmenue)
                    Divider()
                    Section("Plugins") {
                        ForEach(Modul.allCases.map(Kachelgruppe.modul), id: \.self, content: gruppenmenue)
                    }
                    Divider()
                    SeiteAnlegen(editor: editor)
                    SeiteImportieren(editor: editor)
                    Divider()
                    Button("Aus Bibliothek …") { editor.bibliothekZeigen(platz: editor.platz) }
                    if let a = editor.ablage, a.kachel != nil { Button("Kopierte Kachel einfügen") { editor.einfuegen(a) } }
                    if editor.store.config.aktiv(.sq) {
                        Button("Meterbridge und Kanalzüge …") { editor.kanalzuege() }
                    }
                }
                .fixedSize()
                Button("Rückgängig", systemImage: "arrow.uturn.backward") { editor.rueckgaengig() }
                    .labelStyle(.iconOnly)
                    .disabled(editor.schritte.isEmpty)
                Button("Wiederholen", systemImage: "arrow.uturn.forward") { editor.wiederholen() }
                    .labelStyle(.iconOnly)
                    .disabled(editor.wiederholbar.isEmpty)
                Menu(editor.layout.name) {
                    ForEach(editor.layouts) { l in Button(l.name) { editor.waehlen(l.id) } }
                }
                .fixedSize()
                Spacer(minLength: 4)
                Button("Hilfe", systemImage: "questionmark.circle") { Hilfe.aktuell.zeigen("bearbeiten") }
                    .labelStyle(.iconOnly)
                Button("Verwerfen") { editor.verwerfen() }
                Button("Fertig") { editor.fertig() }.buttonStyle(.borderedProminent)
            }
        .controlSize(.large)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

