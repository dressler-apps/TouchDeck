import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Bedienung und Bearbeitung der Tasten: aktuelle Seite, offene Ordner, laufende Programme.
@MainActor @Observable
final class Tastatur {
    private(set) var ordner: [Int] = []
    /// Pfade der laufenden Programme.
    private(set) var laufend: Set<String> = []
    let ha: HomeAssistant
    let sq: SQ
    let ton = Ton()
    /// Offenes Fenster für EQ, Gate, Comp oder FX.
    let fenster = SQFenster()
    /// Offener Lautstärkeregler; `wert` von 0 bis 1.
    private(set) var lautregler: (regler: TastenRegler, wert: Double)?
    @ObservationIgnored private var lautstart = 0.0

    /// Zuletzt benutztes anderes Programm; dorthin gehen Kürzel und Text nach einem Dialog.
    @ObservationIgnored private var vorher: NSRunningApplication?
    /// Laufende Sequenz; ein zweiter Druck auf dieselbe Taste bricht sie ab.
    private(set) var ablauf: Ablauf?
    @ObservationIgnored private var ablaufTask: Task<Void, Never>?
    /// Zuletzt gesendete Solltemperatur, bis Home Assistant sie meldet.
    private(set) var gesendet: [String: (grad: Double, um: Date)] = [:]
    @ObservationIgnored private var zweiterTipp: [String: Task<Void, Never>] = [:]

    @ObservationIgnored let store: ConfigStore

    init(store: ConfigStore, ha: HomeAssistant, sq: SQ) {
        self.store = store
        self.ha = ha
        self.sq = sq
        let zentrale = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            zentrale.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.laufendeLesen() }
            }
        }
        zentrale.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let kennung = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let kennung, kennung != ProcessInfo.processInfo.processIdentifier else { return }
                self?.vorher = NSRunningApplication(processIdentifier: kennung)
            }
        }
        laufendeLesen()
    }

    private func laufendeLesen() {
        laufend = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
    }

    var feld: Tastenfeld {
        var feld = Tastenplan.feld(store.gezeigteTasten, seite: 0, ordner: ordner)
        for (i, b) in store.gezeigt.bausteine.enumerated() where b.kachel.typ == .einzeltaste {
            feld[String(Self.einzeln + i)] = b.kachel.taste
        }
        return feld
    }

    /// Plätze ab hier gehören Einzeltasten: ihre Taste steht im Baustein, nicht im Tastenfeld.
    static let einzeln = 1000

    func einzelPlatz(_ baustein: String) -> Int? {
        store.gezeigt.bausteine.firstIndex { $0.id == baustein && $0.kachel.typ == .einzeltaste }.map { Self.einzeln + $0 }
    }

    /// Seiten des Layouts; jede hat eigene Module und Tasten.
    var seite: Int { min(store.config.aktiveSeite, seitenzahl - 1) }
    var seitenzahl: Int { store.config.grundLayout.seitenzahl }
    var gezeigtesLayout: String { store.gezeigt.id }

    func vonVorne() {
        ordner = []
    }
    var layouts: [Layout] { store.config.layouts }
    var aktivesLayout: String { store.config.layout.id }

    // MARK: Drücken

    func druecken(_ platz: Int) {
        guard let taste = feld[String(platz)] else { return }
        switch taste.art {
        case .ordner:
            if platz < Self.einzeln { ordner.append(platz) }
        case .zurueck:
            if !ordner.isEmpty { ordner.removeLast() }
        case .seiteVor:
            blaettern(1)
        case .seiteZurueck:
            blaettern(-1)
        case .mehrfach:
            sequenz(taste, rueckwaerts: false)
        case .thermostat:
            tippThermostat(taste)
        default:
            Task { await ausfuehren(taste) }
        }
    }

    // MARK: Halten

    func hatHalten(_ taste: Taste) -> Bool {
        regler(taste) != nil || taste.art == .thermostat || taste.art == .mehrfach && !Sequenz.rueckwaerts(taste.schritte ?? []).allSatisfy { $0.art == .pause }
    }

    func halten(_ platz: Int) {
        guard let taste = feld[String(platz)] else { return }
        if taste.art == .mehrfach { sequenz(taste, rueckwaerts: true) }
        if taste.art == .thermostat { temperatur(taste, um: nil) }
        if let r = regler(taste) { reglerOeffnen(r) }
    }

    // MARK: Lautstärke

    /// Das Standard-Ausgabegerät des Mac; Monitore lassen sich nicht regeln.
    var ausgabe: Tongeraet? { ton.geraete.first { $0.ausgabe && $0.standard } }

    /// Der Regler, den Halten dieser Taste öffnet.
    func regler(_ taste: Taste) -> TastenRegler? {
        if taste.macLautstaerke {
            ton.auffrischen()
            return TastenRegler(name: ausgabe?.name ?? "Mac", wert: ausgabe?.lautstaerke, farbe: Theme.cyan) { [weak self] wert in
                if let self, let g = ausgabe { ton.lautstaerke(g, wert) }
            }
        }
        return Plugins.fuer(taste.art)?.tasteRegler(taste.art.rawValue, taste.daten)
    }

    /// Nur mit bekanntem Stand; sonst würde blind geschrieben.
    func reglerOeffnen(_ regler: TastenRegler) {
        guard let wert = regler.wert else { return }
        lautregler = (regler, wert)
        lautstart = wert
    }

    /// `strecke`: Zugweg für den ganzen Regler.
    func reglerZiehen(_ hoehe: CGFloat, strecke: CGFloat) {
        guard let r = lautregler else { return }
        let wert = min(max(lautstart - Double(hoehe / strecke), 0), 1)
        guard abs(wert - r.wert) >= 0.005 else { return }
        lautregler?.wert = wert
        r.regler.setzen(wert)
    }

    func reglerSchliessen() {
        lautregler = nil
    }

    // MARK: Sequenz

    func ablaufAbbrechen() {
        ablaufTask?.cancel()
    }

    private func sequenz(_ taste: Taste, rueckwaerts: Bool) {
        if ablauf != nil {
            if ablauf?.taste == taste { ablaufTask?.cancel() }
            return
        }
        let alle = taste.schritte ?? []
        let schritte = rueckwaerts ? Sequenz.rueckwaerts(alle) : alle
        guard !schritte.isEmpty else { return }
        ablauf = Ablauf(taste: taste, text: "0/\(schritte.count)")
        ablaufTask = Task {
            defer { ablauf = nil }
            var davor: Taste?
            for (i, schritt) in schritte.enumerated() {
                // Nicht alles gleichzeitig an Home Assistant schicken.
                if davor?.art == .ha && schritt.art == .ha { try? await Task.sleep(for: .milliseconds(450)) }
                guard !Task.isCancelled else { return }
                guard await ausfuehren(schritt) else { return await ergebnis("FEHLER") }
                guard !Task.isCancelled else { return }
                ablauf?.text = "\(i + 1)/\(schritte.count)"
                // Ein geöffnetes Programm braucht einen Moment, bevor es Eingaben annimmt.
                if [.programm, .datei, .adresse].contains(schritt.art) { try? await Task.sleep(for: .milliseconds(900)) }
                davor = schritt
            }
            let soll = Sequenz.soll(schritte)
            guard !soll.isEmpty else { return }
            // Nachsehen, ob wirklich alles geschaltet hat; höchstens zweimal nachschicken.
            ablauf?.text = "prüfen"
            for runde in 0...2 {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                let offen = soll.filter { id, an in
                    ha.zustaende[id].map { $0.wert != (an ? "on" : "off") } ?? false
                }
                if offen.isEmpty { return await ergebnis("OK") }
                if runde == 2 { return await ergebnis("FEHLER") }
                for (id, an) in offen { ha.rufen("homeassistant", an ? "turn_on" : "turn_off", [id]) }
            }
        }
    }

    private func ergebnis(_ text: String) async {
        ablauf?.text = text
        try? await Task.sleep(for: .seconds(2))
    }

    // MARK: Thermostat

    /// Antippen wärmer, Doppeltipp kälter.
    private func tippThermostat(_ taste: Taste) {
        guard let id = taste.ziel else { return }
        let stufe = taste.stufe ?? 1
        if let wartend = zweiterTipp.removeValue(forKey: id) {
            wartend.cancel()
            temperatur(taste, um: -stufe)
        } else {
            zweiterTipp[id] = Task {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled else { return }
                zweiterTipp[id] = nil
                temperatur(taste, um: stufe)
            }
        }
    }

    /// Eingestellte Temperatur, inklusive der gerade gesendeten.
    func solltemperatur(_ id: String) -> Double? {
        if let g = gesendet[id], Date().timeIntervalSince(g.um) < 8 { return g.grad }
        return ha.zustaende[id]?.soll
    }

    /// `um == nil`: feste Temperatur. Ohne bekannten Stand wird nichts geschrieben.
    private func temperatur(_ taste: Taste, um: Double?) {
        guard ha.verbunden, let id = taste.ziel, let z = ha.zustaende[id],
              let basis = um == nil ? (taste.grad ?? 21) : solltemperatur(id) else { return }
        let grad = Temperatur.naechste(basis, um: um ?? 0, min: z.tief ?? 5, max: z.hoch ?? 30, raster: z.raster ?? 0.5)
        gesendet[id] = (grad, Date())
        ha.rufen("climate", "set_temperature", [id], daten: ["temperature": grad])
    }

    /// `false`, wenn der Schritt nicht möglich war und eine Mehrfachaktion abbrechen soll.
    @discardableResult
    private func ausfuehren(_ taste: Taste) async -> Bool {
        if let modul = Tastenart(taste.art).flatMap(Modul.init), !store.config.aktiv(modul) {
            melden("„\(modul.name)“ ist ausgeschaltet.")
            return false
        }
        switch taste.art {
        case .programm, .datei:
            guard let pfad = taste.ziel else { return true }
            let url = URL(fileURLWithPath: pfad)
            // Programme holt das System nach vorn, wenn sie schon laufen.
            if !NSWorkspace.shared.open(url) {
                melden("„\(url.lastPathComponent)“ lässt sich nicht öffnen.")
                return false
            }
        case .adresse:
            if let url = taste.ziel.flatMap(Tastenplan.adresse) { NSWorkspace.shared.open(url) }
        case .medien:
            guard let aktion = taste.ziel.flatMap(MedienAktion.init) else { return true }
            guard darfSenden() else { return false }
            Senden.medien(aktion)
        case .kuerzel:
            guard let kuerzel = taste.kuerzel else { return true }
            guard darfSenden() else { return false }
            await fokusZurueck()
            Senden.kuerzel(kuerzel)
        case .text:
            guard let text = taste.ziel else { return true }
            guard darfSenden() else { return false }
            await fokusZurueck()
            await Senden.text(text)
        case .ha:
            guard let id = taste.ziel else { return true }
            // Dass nichts verbunden ist, steht schon auf der Taste.
            guard ha.verbunden else { return false }
            if let grad = taste.grad {
                ha.rufen("climate", "set_temperature", [id], daten: ["temperature": grad])
            } else if let befehl = taste.befehl, HomeAssistant.schaltbar.contains(String(id.prefix { $0 != "." })) {
                ha.rufen("homeassistant", befehl == "on" ? "turn_on" : befehl == "off" ? "turn_off" : "toggle", [id])
            } else {
                ha.ausloesen(id)
            }
        case .haGruppe:
            guard ha.verbunden, let ids = taste.ziele else { return false }
            // Ist eines an, geht alles aus, sonst alles an.
            let an = ids.contains { ha.zustaende[$0]?.wert == "on" }
            ha.rufen("homeassistant", an ? "turn_off" : "turn_on", ids)
        case .sq:
            guard let t = taste.sq.map(sq.aufgeloest) else { return true }
            // Dass nichts verbunden ist, steht schon auf der Taste.
            switch t.funktion {
            case .mute: return sq.muteUmschalten(t.kanaele)
            case .lauter: return t.kanaele.map { sq.pegelSchritt($0, um: t.db) }.allSatisfy { $0 }
            case .leiser: return t.kanaele.map { sq.pegelSchritt($0, um: -t.db) }.allSatisfy { $0 }
            case .pegelSetzen: return t.kanaele.map { sq.pegelSetzen($0, SQPegel.wert(t.db)) }.allSatisfy { $0 }
            case .pegel: return true
            case .waehlen: sq.waehlen(t, titel: taste.titel)
            case .sends: sq.ansicht.umschalten(t.nr)
            case .szene: return sq.szeneLaden(t.nr)
            case .softKey: return sq.softKey(t.nr)
            case .tempo: return sq.tap()
            case .fx: fenster.fxOeffnen(t.nr - 1)
            case .usb:
                if let grund = sq.usb(t.befehl, multitrack: t.multitrack) {
                    melden(grund)
                    return false
                }
            }
        case .layout:
            guard let id = taste.ziel, store.config.layouts.contains(where: { $0.id == id }) else { return false }
            store.aendern { $0.aktivesLayout = id }
        case .pause:
            try? await Task.sleep(for: .seconds(min(max(Double(taste.ziel ?? "") ?? 1, 0), 60)))
        case .ordner, .zurueck, .seiteVor, .seiteZurueck, .mehrfach, .thermostat:
            break
        default:
            guard let p = Plugins.fuer(taste.art) else { melden("Das Plugin dieser Taste fehlt."); return false }
            return await p.tasteAusfuehren(taste.art.rawValue, taste.daten)
        }
        return true
    }

    private func darfSenden() -> Bool {
        if Senden.erlaubt { return true }
        melden("Für Tastenkürzel, Text und Medientasten braucht TouchDeck die Freigabe unter Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen.")
        return false
    }

    func zurueckZumVorigen() {
        if NSApp.isActive { vorher?.activate() }
    }

    /// Nach einem Dialog ist TouchDeck selbst vorn; dann zurück zum vorigen Programm.
    private func fokusZurueck() async {
        guard NSApp.isActive, let vorher else { return }
        vorher.activate()
        try? await Task.sleep(for: .milliseconds(250))
    }

    func ordnerVerlassen() {
        if !ordner.isEmpty { ordner.removeLast() }
    }

    func blaettern(_ schritt: Int) {
        guard seitenzahl > 1 else { return }
        let neu = ((seite + schritt) % seitenzahl + seitenzahl) % seitenzahl
        ordner = []
        reglerSchliessen()
        fenster.schliessen()
        store.aendern { $0.aktiveSeite = neu }
    }

    // MARK: Bearbeiten

    private func aendern(_ aenderung: (inout Tastenfeld) -> Void) {
        store.aendern { Tastenplan.aendern(&$0.tasten, seite: 0, ordner: ordner, aenderung) }
    }

    func setzen(_ platz: Int, _ taste: Taste?) {
        guard platz >= Self.einzeln else { return aendern { $0[String(platz)] = taste } }
        let i = platz - Self.einzeln
        guard store.gezeigt.bausteine.indices.contains(i) else { return }
        let id = store.gezeigt.bausteine[i].id
        store.aendern { c in
            c.layoutAendern { l in
                if let i = l.bausteine.firstIndex(where: { $0.id == id }) { l.bausteine[i].kachel.taste = taste }
            }
        }
    }

    /// Vertauscht zwei Plätze derselben Ebene.
    func verschieben(von: Int, nach: Int) {
        aendern { feld in
            let a = feld[String(von)]
            feld[String(von)] = feld[String(nach)]
            feld[String(nach)] = a
        }
    }

    /// Eine Datei oder ein Programm, etwa aus dem Finder auf eine Taste gezogen.
    func ablegen(_ url: URL, auf platz: Int) {
        setzen(platz, Self.taste(fuer: url))
    }

    private static func taste(fuer url: URL) -> Taste {
        guard url.isFileURL else { return Taste(art: .adresse, titel: url.host, ziel: url.absoluteString) }
        let programm = url.pathExtension == "app"
        let name = programm ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        return Taste(art: programm ? .programm : .datei, titel: name, ziel: url.path)
    }

    func programmFragen(vorher: String? = nil) -> Taste? {
        let laufend = laufend
        let pfade = Zielquellen.installiert()
        let wahl = ZielWahl.waehlen(store, vorher: vorher.map { [$0] } ?? []) {
            Zielquellen.programme(pfade, laufend: laufend) { [weak self] in self?.dateiFragen(programme: true)?.ziel }
        }
        return wahl?.first.map { Self.taste(fuer: URL(fileURLWithPath: $0)) }
    }

    func dateiFragen(programme: Bool = false) -> Taste? {
        let wahl = NSOpenPanel()
        if programme {
            wahl.directoryURL = URL(fileURLWithPath: "/Applications")
            wahl.allowedContentTypes = [.application]
        } else {
            wahl.canChooseDirectories = true
        }
        vorn(wahl)
        guard wahl.runModal() == .OK, let url = wahl.url else { return nil }
        return Self.taste(fuer: url)
    }

    /// Eine neue Taste dieser Art; `nil`, wenn die Auswahl abgebrochen wurde.
    /// Eigenes Symbol und Herkunft der alten bleiben, der Titel nur bei gleicher Art.
    func neueTaste(_ art: Tastenart, alt: Taste? = nil, schritt: Bool = false) -> Taste? {
        if let alt, Tastenart(alt.art) != art, (alt.tasten?.count ?? 0) > 1 || (alt.schritte?.isEmpty == false),
           !Dialog.fragen("Der Inhalt von „\(alt.titel ?? "Taste")“ geht dabei verloren.", knopf: "Ersetzen") { return nil }
        let neu: Taste?
        switch art {
        case .ha: neu = haFragen(alt)
        case .programm: neu = programmFragen(vorher: alt?.ziel)
        case .datei: neu = dateiFragen()
        case .sq:
            guard !store.config.sqAdresse.isEmpty else {
                melden("Noch kein Pult eingerichtet. Die Adresse steht unter „Einstellungen“ → „Verbindungen“.")
                return nil
            }
            neu = Taste(art: .sq, sq: alt?.sq ?? SQTaste())
        case .adresse: neu = Taste(art: .adresse)
        case .kuerzel: neu = Taste(art: .kuerzel)
        case .text: neu = Taste(art: .text, ziel: "")
        case .mehrfach: neu = Taste(art: .mehrfach, titel: "Sequenz", zeichen: "square.stack.3d.up.fill", schritte: [])
        case .medien: neu = .medien(.playpause)
        case .layout:
            let l = layouts.first { $0.id != aktivesLayout } ?? layouts.first
            neu = Taste(art: .layout, titel: l?.name, ziel: l?.id)
        case .ordner: neu = Tastenplan.neuerOrdner("Ordner")
        case .seiteZurueck: neu = Taste(art: .seiteZurueck)
        case .seiteVor: neu = Taste(art: .seiteVor)
        case .pause: neu = Taste(art: .pause, ziel: "1")
        default:
            let art = Taste.Art(rawValue: art.rawValue)
            guard let p = Plugins.fuer(art) else { return nil }
            var t = Taste(art: art)
            t.daten = p.tasteNeu(art.rawValue)
            neu = t
        }
        guard var t = neu else { return nil }
        if schritt { return t }
        if let alt {
            t.bild = alt.bild
            (t.zeichen, t.zeichenfarbe) = (alt.zeichen ?? t.zeichen, alt.zeichenfarbe)
            t.vorlage = alt.vorlage
            if alt.art == t.art, let titel = alt.titel { t.titel = titel }
        }
        return t
    }

    /// Home-Assistant-Geräte, die dieses Layout schon zeigt.
    var haImLayout: Set<String> { store.gezeigt.haZiele }

    /// Die gemeinsame Auswahl; `nil`: abgebrochen.
    func haWaehlen(_ verwendung: HAVerwendung, _ titel: String, vorher: [String] = [], mehrfach: Bool = false,
                   auchMehrere: Bool = false) -> [String]? {
        let ha = ha, imLayout = haImLayout
        return ZielWahl.waehlen(store, vorher: vorher, mehrfach: mehrfach,
                                mehrere: auchMehrere ? { Zielquellen.ha(ha, .gruppe, titel: titel, imLayout: imLayout) } : nil) {
            Zielquellen.ha(ha, verwendung, titel: titel, imLayout: imLayout)
        }
    }

    /// Titel ohne den Raum, den man ohnehin kennt.
    func haTitel(_ id: String) -> String {
        let raum = ha.verzeichnis.raum(id).flatMap { ha.verzeichnis.raeume[$0]?.name }
        return Zielquellen.kurzName(ha.zustaende[id]?.name ?? id, raum: raum)
    }

    /// Eine Auswahl für alles: aus Thermostat wird die Thermostat-Taste, aus mehreren Geräten eine Gruppe.
    func haFragen(_ alt: Taste? = nil) -> Taste? {
        let vorher = alt?.ziele ?? alt.flatMap { $0.art == .ha || $0.art == .thermostat ? $0.ziel : nil }.map { [$0] } ?? []
        guard let ids = haWaehlen(.taste, "Home Assistant wählen", vorher: vorher, mehrfach: alt?.art == .haGruppe, auchMehrere: true),
              let id = ids.first else { return nil }
        if ids.count > 1 { return Taste(art: .haGruppe, titel: alt?.art == .haGruppe ? alt?.titel : "Gruppe", ziele: ids) }
        if id.hasPrefix("climate.") {
            return Taste(art: .thermostat, titel: haTitel(id), ziel: id, grad: alt?.grad ?? 21, stufe: alt?.stufe ?? 1)
        }
        return Taste(art: .ha, titel: haTitel(id), ziel: id)
    }

    /// Belegt den Platz nur, wenn die Auswahl nicht abgebrochen wurde.
    func belegen(_ platz: Int, _ taste: Taste?) {
        if let taste { setzen(platz, taste) }
    }

    /// Eigenes Symbol; die Datei wird kopiert, damit sie nicht verloren geht.
    func bildFragen() -> String? {
        let wahl = NSOpenPanel()
        wahl.message = "Bild für die Taste"
        wahl.allowedContentTypes = [.image]
        vorn(wahl)
        guard wahl.runModal() == .OK, let von = wahl.url else { return nil }
        guard let pfad = WebIcons.gemeinsam.uebernehmen(von) else {
            melden("Das Bild ließ sich nicht übernehmen.")
            return nil
        }
        return pfad
    }

    func entfernen(_ platz: Int) {
        if let t = feld[String(platz)], t.art == .ordner, (t.tasten?.count ?? 0) > 1,
           !bestaetigen("Ordner „\(t.titel ?? "")“ mit allen Tasten darin entfernen?") { return }
        setzen(platz, nil)
    }

    private func vorn(_ fenster: NSWindow) { Dialog.vorn(fenster) }
    private func bestaetigen(_ frage: String) -> Bool { Dialog.bestaetigen(frage) }
    private func melden(_ text: String) { Dialog.melden(text) }
}
