import UniformTypeIdentifiers
import AppKit
import SwiftUI

@main
struct TouchDeckApp {
    @MainActor static func main() {
        let argumente = CommandLine.arguments
        // Prüft beim Bauen, ob jedes mitgelieferte Plugin lädt.
        if argumente.contains("--plugins") {
            var ordner = Bundle.main.builtInPlugInsURL ?? URL(filePath: "/")
            #if DEBUG
            // Nur in Entwickler-Builds: In der ausgelieferten App lädt nichts ohne Zustimmung.
            if let weiterer = argumente.drop(while: { $0 != "--plugins" }).dropFirst().first {
                let eigene = URL(filePath: weiterer)
                Plugins.einrichten(eigenerOrdner: eigene, erlaubt: Set(Plugins.dateien(in: eigene).compactMap(Plugins.abdruck)))
                for e in Plugins.eintraege { print(e.mitgeliefert ? "mitgeliefert" : "eigene", e.datei.lastPathComponent, e.version ?? "–", e.hinweis) }
                exit(0)
            }
            ordner = Plugins.ordner
            #endif
            let (plugins, fehler) = Plugins.laden(aus: ordner)
            print("Plugins: " + plugins.keys.sorted().joined(separator: " "))
            fehler.forEach { print($0) }
            exit(fehler.isEmpty && !plugins.isEmpty ? 0 : 1)
        }
        Plugins.einrichten()
        if let i = argumente.firstIndex(of: "--standbild"), i + 1 < argumente.count {
            exit(standbild(nach: argumente[i + 1]) ? 0 : 1)
        }
        if argumente.contains("--messen") {
            messen()
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    /// Rendert das Dashboard mit der Standardanordnung als PNG (zum Vergleich mit dem Entwurf).
    @MainActor private static func standbild(nach pfad: String) -> Bool {
        let datei = FileManager.default.temporaryDirectory.appending(path: "touchdeck-standbild-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: datei) }
        // Zum Prüfen: „--config <Datei>“ zeigt eine Kopie dieser Anordnung.
        let argumente = CommandLine.arguments
        if let i = argumente.firstIndex(of: "--config"), i + 1 < argumente.count {
            try? FileManager.default.copyItem(at: URL(fileURLWithPath: argumente[i + 1]), to: datei)
        }
        let store = ConfigStore(datei: datei)
        let messwerte = gemessen(store, sekunden: 5)
        let renderer = ImageRenderer(content: DashboardView(store: store, messwerte: messwerte, tastatur: Tastatur(store: store, ha: messwerte.ha, sq: messwerte.sq),
                                                             editor: LayoutEditor(store: store), standbild: true)
            .frame(width: store.config.layout.istHochkant ? 1200 : 1920, height: store.config.layout.istHochkant ? 1860 : 720))
        guard let bild = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: bild).representation(using: .png, properties: [:])
        else { return false }
        return (try? png.write(to: URL(fileURLWithPath: pfad))) != nil
    }

    @MainActor private static func gemessen(_ store: ConfigStore, sekunden: Int) -> Messwerte {
        Plugins.werteVerbinden(store)
        let messwerte = Messwerte(store: store)
        var geladen = false
        Task {
            for p in Plugins.geladen.values { await p.einmalLaden() }
            geladen = true
        }
        let ende = Date() + 25
        while !geladen && Date() < ende { RunLoop.main.run(until: Date() + 0.1) }
        messwerte.messen()
        for _ in 0..<sekunden {
            Thread.sleep(forTimeInterval: 1)
            messwerte.messen()
        }
        return messwerte
    }

    /// Gibt die gemessenen Werte aus, zum Vergleich mit Stats.
    @MainActor private static func messen() {
        let datei = FileManager.default.temporaryDirectory.appending(path: "touchdeck-messen-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: datei) }
        let m = gemessen(ConfigStore(datei: datei), sekunden: 2)
        for (kennung, p) in Plugins.geladen.sorted(by: { $0.key < $1.key }) { print(kennung, p.status) }
        for (id, g) in m.werte.sorted(by: { $0.key < $1.key }) { print(id, g.zahl, g.einheit) }
        for (pfad, l) in m.laufwerke.sorted(by: { $0.key < $1.key }) {
            print(pfad, l.name, "\(Int((l.fuellstand * 100).rounded())) %",
                  "lesen", Messwerte.rate(l.lesen), "schreiben", Messwerte.rate(l.schreiben))
        }
    }
}

/// Nimmt Klicks und Tipper an, ohne dem Programm im Vordergrund die Tastatur wegzunehmen.
/// Nur so landen Tastenkürzel und Text dort, wo gerade gearbeitet wird.
private final class Deckfenster: NSPanel {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: `defer`)
        hidesOnDeactivate = false
    }

    /// Nur beim Bearbeiten, für Suchfelder und Titel.
    var nimmtEingaben = false
    var vollbild = false
    /// Angeheftet fährt das Fenster über den Bildschirmrand hinaus.
    var angeheftet = false
    /// Sonst schiebt macOS das Fenster unter die Menüleiste.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        vollbild || angeheftet ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
    override var canBecomeKey: Bool { nimmtEingaben }
    override var canBecomeMain: Bool { false }
}

private final class Deckansicht<Inhalt: View>: NSHostingView<Inhalt> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class ErsterKlickKnopf: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = ConfigStore()
    private lazy var messwerte = Messwerte(store: store)
    private lazy var editor = LayoutEditor(store: store)
    /// Fensterlage vor dem Bearbeiten, falls dafür vergrößert wurde.
    private var vorDemBearbeiten: NSRect?
    /// Fensterlage vor dem Vollbild.
    private var vorDemVollbild: NSRect?
    private let vollbild = Vollbild()
    private var vollbildEinstellung = false
    /// Die Menüleiste ist gerade verdeckt; Fensterlage davor.
    private var verdeckt = false
    private var vorDemVerdecken: NSRect?
    private lazy var anheftung = Anheftung(fenster: fenster)
    /// Fensterlage vor dem Anheften.
    private var vorDemAnheften: NSRect?
    private var titelleiste: NSTitlebarAccessoryViewController?
    private weak var tastatur: Tastatur?
    private var fenster: NSWindow!
    private var statusItem: NSStatusItem!
    private var grundtitel = ""
    private let zuweisung = SQZuweisung()
    private let touch = TouchEingabe.aktuell
    private var gewaehlterBildschirm: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension == "app" { Plugins.ordnerAnlegen() }
        Plugins.werteVerbinden(store)
        Wirt.melden = { Dialog.melden($0) }
        Wirt.kuerzelSenden = { code, flags in
            guard !Sperre.aktiv, Senden.erlaubt else { return false }
            Senden.kuerzel(Kuerzel(code: code, flags: NSEvent.ModifierFlags(rawValue: flags), zeichen: nil))
            return true
        }
        Wirt.reglerOeffnen = { [weak self] in self?.tastatur?.reglerOeffnen($0) }
        Wirt.reglerZiehen = { [weak self] in self?.tastatur?.reglerZiehen($0, strecke: $1) }
        Wirt.reglerSchliessen = { [weak self] in self?.tastatur?.reglerSchliessen() }
        Wirt.reglerOffen = { [weak self] in self?.tastatur?.lautregler != nil }
        Wirt.freigabenZeigen = { Freigaben.aktuell.zeigen() }
        Wirt.dateiWaehlen = { hinweis, endung, fertig in
            Dialog.nachher {
                let wahl = NSOpenPanel()
                wahl.message = hinweis
                wahl.allowedContentTypes = UTType(filenameExtension: endung).map { [$0] } ?? []
                Dialog.vorn(wahl)
                if wahl.runModal() == .OK, let url = wahl.url { fertig(url) }
            }
        }
        store.ueberwachen()
        messwerte.starten()
        hauptmenueAnlegen()
        fensterAnlegen()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "square.grid.3x3.square", accessibilityDescription: "TouchDeck")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading
        layoutAnzeigen()
        zeigen()
        touchEinrichten()
        vollbild.bearbeiten = { [weak self] in self?.layoutBearbeiten() }
        vollbild.beendenZeigen = { [weak self] in self?.beendenMenue() }
        vollbild.menueZeigen = { [weak self] in self?.vollbildMenue() }
        vollbildBeobachten()
        menueleisteBeobachten()
        anheftungEinrichten()
        freigabenEinrichten()
        if store.ersterStart { einrichtungZeigen() }
        freigabeFuehren()
        Updater.shared.starten()
    }

    /// Fehlt eine Freigabe für die Touch-Bedienung, einmal die Einstellungen mit der Anleitung öffnen.
    /// Danach erst wieder, wenn sie zwischendurch erteilt war.
    private func freigabeFuehren() {
        Task {
            try? await Task.sleep(for: .seconds(2))
            let schluessel = "touchFreigabeGezeigt"
            guard touch.freigabeFehlt else { return UserDefaults.standard.set(false, forKey: schluessel) }
            guard !UserDefaults.standard.bool(forKey: schluessel) else { return }
            UserDefaults.standard.set(true, forKey: schluessel)
            if !editor.aktiv { einstellungenZeigen() }
        }
    }

    /// Gewählter Bildschirm: Fenster dorthin, auch wenn er erst später bereit ist (Anmeldung, Aufwachen, Einstecken).
    private func touchEinrichten() {
        touch.bildschirmName = { [store] in store.config.bildschirm ?? "" }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.bildschirmUebernehmen()
                self?.aufBildschirm()
            }
        }
        bildschirmUebernehmen()
        bildschirmBeobachten()
        aufBildschirm()
        touch.starten()
    }

    /// Wer schon das erprobte Display benutzt, braucht nichts zu wählen.
    private func bildschirmUebernehmen() {
        let name = TouchEingabe.bekannt.schirm
        guard store.config.bildschirm == nil, TouchEingabe.schirm(name) != nil,
              TouchEingabe.istBekanntAngeschlossen else { return }
        store.aendern { $0.bildschirm = name }
    }

    private func bildschirmBeobachten() {
        let bisher = withObservationTracking { store.config.bildschirm } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                Plugins.schalten(self.store.config)
                if self.store.config.bildschirm != self.gewaehlterBildschirm {
                    self.aufBildschirm()
                    self.touch.neuStarten()
                }
                self.bildschirmBeobachten()
            }
        }
        gewaehlterBildschirm = bisher
    }

    /// Hochkant füllt das Fenster den Bildschirm, sonst wird es darauf eingepasst.
    private func aufBildschirm() {
        if vollbild.aktiv || verdeckt { return fuellen() }
        defer { anheftung.ausrichten() }
        guard let schirm = TouchEingabe.schirm(store.config.bildschirm ?? "") else { return }
        let platz = schirm.visibleFrame
        if store.config.layout.istHochkant {
            fenster.setFrame(platz, display: true)
        } else if fenster.screen != schirm {
            var r = fenster.frame
            let faktor = min(1, platz.width / r.width, platz.height / r.height)
            r.size = NSSize(width: (r.width * faktor).rounded(), height: (r.height * faktor).rounded())
            r.origin = NSPoint(x: platz.midX - r.width / 2, y: platz.midY - r.height / 2)
            fenster.setFrame(r, display: true)
        }
    }

    /// Das Kapitel richtet sich danach, was gerade ansteht.
    @objc private func hilfeZeigen() {
        Hilfe.aktuell.zeigen(touch.freigabeFehlt ? "touch" : !editor.aktiv ? "start" : editor.app ? "einrichtung" : "bearbeiten")
    }

    @objc private func neuesZeigen() {
        Hilfe.aktuell.zeigen("neu")
    }

    @objc private func freigabenZeigen() {
        zeigen()
        Freigaben.aktuell.zeigen()
    }

    /// Sagt dem Assistenten, was gebraucht wird, und zeigt ihn von selbst, wenn die Touch-Bedienung blockiert ist.
    private func freigabenEinrichten() {
        let f = Freigaben.aktuell
        f.gebraucht = { [store, touch] in
            var art: Set<Freigaben.Art> = [.bedienung]
            if touch.geraetName != nil { art.insert(.eingabe) }
            for p in Plugins.geladen.values where store.config.aktiv(Modul(rawValue: p.kennung)) {
                art.formUnion(p.eigeneFreigaben.filter { $0.gebraucht() }.map { Freigaben.Art(rawValue: $0.kennung) })
            }
            let typen = Set(store.config.moeglicheKacheln.map(\.typ))
            // Was die Plugins der vorhandenen Kacheln brauchen.
            let plugins = Set(typen.compactMap { typ in Modul(typ).flatMap { store.config.aktiv($0) ? Plugins[$0.rawValue]?.freigaben : nil } }.joined())
            for (name, freigabe): (String, Freigaben.Art) in [("vollzugriff", .vollzugriff), ("kontakte", .kontakte), ("netz", .netz),
                                                             ("kalender", .kalender), ("downloads", .downloads)]
            where plugins.contains(name) { art.insert(freigabe) }
            if store.config.aktiv(.homeAssistant) || store.config.aktiv(.sq) { art.insert(.netz) }
            return art
        }
        f.netzVerbunden = { [messwerte] in messwerte.ha.verbunden || messwerte.sq.verbunden }
        // Beim ersten Start führt die Einrichtung; sonst nur, wenn ein Touchscreen da ist und nicht bedient werden kann.
        Task {
            try? await Task.sleep(for: .seconds(3))
            if !store.ersterStart && touch.freigabeFehlt { Freigaben.aktuell.zeigen() }
        }
    }

    @objc private func einrichtungZeigen() {
        einstellungenZeigen()
        editor.einrichtung = true
    }

    /// Dezent: Name des geladenen Layouts in der Menüleiste und im Fenstertitel; folgt jeder Änderung.
    private func layoutAnzeigen() {
        let name = withObservationTracking { store.config.layout.name } onChange: { [weak self] in
            Task { @MainActor in self?.layoutAnzeigen() }
        }
        statusItem.button?.attributedTitle = NSAttributedString(string: " " + name, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        fenster.title = grundtitel + " · " + name
        ebeneSetzen()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Kommt das erneute Öffnen noch während des Starts, gibt es das Fenster noch nicht; der Start zeigt es selbst.
        if fenster != nil { zeigen() }
        return true
    }

    private func fensterAnlegen() {
        fenster = Deckfenster(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 450),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        // Die Version steht als Knopf daneben.
        fenster.title = "TouchDeck"
        grundtitel = fenster.title
        fenster.identifier = NSUserInterfaceItemIdentifier("deck")
        fenster.appearance = NSAppearance(named: .darkAqua)
        fenster.backgroundColor = .black
        fenster.isReleasedWhenClosed = false
        // Die Lage merkt sich `setFrameAutosaveName`; die Wiederherstellung von macOS käme nachträglich und höbe das Vollbild auf.
        fenster.isRestorable = false
        fenster.contentAspectRatio = NSSize(width: 8, height: 3)
        fenster.contentMinSize = NSSize(width: 960, height: 360)
        let tastatur = Tastatur(store: store, ha: messwerte.ha, sq: messwerte.sq)
        Plugins.schalten(store.config)
        for p in Plugins.geladen.values where store.config.aktiv(Modul(rawValue: p.kennung)) { p.appStart() }
        self.tastatur = tastatur
        editor.tastatur = tastatur
        editor.gewechselt = { [weak self] an in self?.bearbeiten(an) }
        editor.auswahlGewechselt = { [weak self] in
            if self?.fenster.firstResponder is NSText { self?.fenster.makeFirstResponder(nil) }
        }
        // Eine suchende Kachel bekommt die Tastatur, ohne dass TouchDeck nach vorn kommt.
        Tippen.fenster = { [weak self] an in
            guard let self, let deck = self.fenster as? Deckfenster, !self.editor.aktiv else { return }
            deck.nimmtEingaben = an
            if an {
                deck.makeKeyAndOrderFront(nil)
            } else if deck.isKeyWindow {
                deck.orderOut(nil)
                deck.orderFrontRegardless()
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let verbraucht = MainActor.assumeIsolated {
                guard let empfaenger = Tippen.empfaenger, e.window === self?.fenster,
                      e.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
                empfaenger(e)
                return true
            }
            return verbraucht ? nil : e
        }
        // Rücktaste und Entfernen (51, 117), außer beim Tippen in ein Feld.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let verbraucht = MainActor.assumeIsolated {
                guard let self, e.keyCode == 51 || e.keyCode == 117, e.window === self.fenster,
                      !(self.fenster.firstResponder is NSText) else { return false }
                return self.editor.entfernenTaste()
            }
            return verbraucht ? nil : e
        }
        let inhalt = Deckansicht(rootView: DashboardView(store: store, messwerte: messwerte, 
                                                         tastatur: tastatur, editor: editor, zuweisung: zuweisung,
                                                         vollbild: vollbild,
                                                         format: { [weak self] f in self?.formatSetzen(f) }))
        inhalt.sizingOptions = []
        fenster.contentView = inhalt
        let knoepfe = titelKnoepfe()
        titelleiste = knoepfe
        fenster.addTitlebarAccessoryViewController(knoepfe)
        fenster.center()
        fenster.setFrameAutosaveName("TouchDeck.Fenster")
    }

    /// Feste Formate halten das Seitenverhältnis, „frei“ lässt es los.
    private func formatSetzen(_ format: String) {
        let hochkant = format == Layout.hochkant
        fenster.contentMinSize = hochkant ? NSSize(width: 480, height: 768) : NSSize(width: 960, height: 360)
        // Im Vollbild zählt nur der Bildschirm; das Format gilt wieder für das Fenster danach.
        if vollbild.aktiv || verdeckt { return fuellen() }
        defer { anheftung.ausrichten() }
        if hochkant {
            fenster.contentResizeIncrements = NSSize(width: 1, height: 1)
            // Auf dem Touch-Display füllt das Fenster den ganzen Schirm.
            if let schirm = TouchEingabe.schirm(store.config.bildschirm ?? "") {
                fenster.setFrame(schirm.visibleFrame, display: true)
            } else if let platz = fenster.screen?.visibleFrame {
                let hoehe = platz.height - 40, oben = fenster.frame.maxY
                fenster.setContentSize(NSSize(width: (hoehe * 10 / 16).rounded(), height: hoehe))
                fenster.setFrameTopLeftPoint(NSPoint(x: fenster.frame.minX, y: oben))
            }
            return
        }
        let teile = format.split(separator: ":").compactMap { Double($0) }
        guard teile.count == 2 else {
            fenster.contentResizeIncrements = NSSize(width: 1, height: 1)
            return
        }
        fenster.contentAspectRatio = NSSize(width: teile[0], height: teile[1])
        var groesse = fenster.contentLayoutRect.size
        groesse.height = (groesse.width * teile[1] / teile[0]).rounded()
        if let platz = fenster.screen?.visibleFrame.size, groesse.height > platz.height - 40 {
            groesse.height = platz.height - 40
            groesse.width = (groesse.height * teile[0] / teile[1]).rounded()
        }
        let oben = fenster.frame.maxY
        fenster.setContentSize(groesse)
        fenster.setFrameTopLeftPoint(NSPoint(x: fenster.frame.minX, y: oben))
    }

    /// „Bearbeiten“ und dasselbe Menü wie am Symbol in der Menüleiste, dort übersieht man es leicht.
    private func titelKnoepfe() -> NSTitlebarAccessoryViewController {
        let halter = NSView()
        var x: CGFloat = 0
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        for (titel, zeichen, aktion) in [("Version \(version)", "sparkles", #selector(neuesZeigen)),
                                         ("Bearbeiten", "pencil", #selector(layoutBearbeiten)),
                                         ("Vollbild", "arrow.up.left.and.arrow.down.right", #selector(vollbildUmschalten)),
                                         ("Menü", "gearshape", #selector(menueZeigen(_:))),
                                         ("Hilfe", "questionmark.circle", #selector(hilfeZeigen))] {
            let knopf = ErsterKlickKnopf(title: titel, target: self, action: aktion)
            knopf.image = NSImage(systemSymbolName: zeichen, accessibilityDescription: nil)
            knopf.imagePosition = .imageLeading
            knopf.bezelStyle = .accessoryBarAction
            knopf.sizeToFit()
            knopf.frame.origin = NSPoint(x: x, y: (28 - knopf.frame.height) / 2)
            x += knopf.frame.width + 8
            halter.addSubview(knopf)
        }
        halter.frame = NSRect(x: 0, y: 0, width: x, height: 28)
        let zusatz = NSTitlebarAccessoryViewController()
        zusatz.view = halter
        zusatz.layoutAttribute = .right
        return zusatz
    }

    @objc private func menueZeigen(_ knopf: NSButton) {
        // Ragt ein Menü rechts über den Bildschirm hinaus, schiebt macOS es auf dem Touch-Monitor kurz danach
        // aus dem Bild. Darum mit Abstand zum rechten Rand öffnen; die Breite wächst beim Anzeigen noch.
        guard let w = knopf.window, let platz = w.screen?.visibleFrame else { return }
        let menue = NSMenu()
        menuNeedsUpdate(menue)
        menue.update()
        let r = w.convertToScreen(knopf.convert(knopf.bounds, to: nil))
        menue.popUp(positioning: nil, at: NSPoint(x: min(r.minX, platz.maxX - menue.size.width - 100), y: r.minY - 4), in: nil)
    }

    @objc private func zeigen() {
        anheftung.sofortOeffnen()
        fenster.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func eintrag(_ titel: String, _ aktion: Selector?, an: Bool = false) {
            let item = NSMenuItem(title: titel, action: aktion, keyEquivalent: "")
            item.target = self
            item.state = an ? .on : .off
            menu.addItem(item)
        }
        if !fenster.isVisible || fenster.isMiniaturized {
            eintrag("TouchDeck anzeigen", #selector(zeigen))
            menu.addItem(.separator())
        }
        menu.addItem(Punkt.unter("Layout wechseln", store.config.layouts.map { l in
            Punkt(l.name, an: l.id == store.config.layout.id) { [editor] in editor.waehlen(l.id) }
        }))
        eintrag("Vollbild", #selector(vollbildUmschalten), an: vollbild.aktiv)
        menu.addItem(anheftenMenue())
        eintrag("Mac-Menüleiste verdecken", #selector(menueleisteUmschalten), an: store.config.ohneMenueleiste)
        eintrag("Bearbeiten", #selector(layoutBearbeiten), an: editor.aktiv)
        eintrag("Einstellungen …", #selector(einstellungenZeigen))
        Freigaben.aktuell.lesen()
        let fehlen = Freigaben.aktuell.fehlende
        eintrag(fehlen == 0 ? "Freigaben …" : "⚠︎ Freigaben … (\(fehlen) fehlen)", #selector(freigabenZeigen))
        eintrag("Einrichtung …", #selector(einrichtungZeigen))
        eintrag("Hilfe …", #selector(hilfeZeigen))
        eintrag("Nach Updates suchen …", #selector(updateSuchen))
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        eintrag("Version \(version) – Was ist neu …", #selector(neuesZeigen))
        if let h = touch.hindernis { eintrag("⚠︎ Touch: \(h.text) …", #selector(touchFreigeben)) }
        menu.addItem(.separator())
        eintrag("TouchDeck beenden", #selector(beenden))
    }

    @objc private func touchFreigeben() {
        if touch.hindernis?.einstellung.isEmpty == true { einstellungenZeigen() } else { touch.einstellungenOeffnen() }
    }

    @objc private func updateSuchen() {
        Task { await Updater.shared.pruefen(vonHand: true) }
    }

    @objc private func einstellungenZeigen() {
        zeigen()
        editor.beginnen(app: true)
    }

    @objc private func layoutBearbeiten() {
        zeigen()
        if editor.aktiv { editor.fertig() } else { editor.beginnen() }
    }

    /// Beim Bearbeiten nimmt das Fenster Eingaben an und ist groß genug für das Panel.
    private func bearbeiten(_ an: Bool) {
        guard let deck = fenster as? Deckfenster else { return }
        if an { Tippen.beenden() }
        deck.nimmtEingaben = an
        if an {
            let inhalt = deck.contentLayoutRect.size
            if !vollbild.aktiv, !verdeckt, inhalt.width < 1440, inhalt.width > inhalt.height, let platz = deck.screen?.visibleFrame {
                vorDemBearbeiten = deck.frame
                let breite = min(1440, platz.width)
                let oben = deck.frame.maxY
                deck.setContentSize(NSSize(width: breite, height: (breite * inhalt.height / inhalt.width).rounded()))
                deck.setFrameTopLeftPoint(NSPoint(x: min(deck.frame.minX, platz.maxX - deck.frame.width), y: oben))
                anheftung.ausrichten()
            }
            NSApp.activate(ignoringOtherApps: true)
            deck.makeKeyAndOrderFront(nil)
        } else {
            if let alt = vorDemBearbeiten { deck.setFrame(alt, display: true) }
            vorDemBearbeiten = nil
            anheftung.ausrichten()
            deck.makeFirstResponder(nil)
            // Die Tastatur zurückgeben, damit Kürzel wieder im Programm davor landen.
            if deck.isKeyWindow {
                deck.orderOut(nil)
                deck.orderFrontRegardless()
            }
            tastatur?.zurueckZumVorigen()
        }
    }

    private func ebeneSetzen() {
        // Im Vollbild liegt das Deck auch über Menüleiste und Dock seines Bildschirms.
        fenster.level = vollbild.aktiv || verdeckt ? .statusBar : store.config.immerImVordergrund || anheftung.aktiv ? .floating : .normal
        Dialog.ueber = fenster.level
        Dialog.deck = fenster
    }

    // MARK: Vollbild

    /// Die Einstellung „Im Vollbild starten“ wirkt beim Start und sofort, wenn man sie umschaltet.
    private func vollbildBeobachten() {
        let an = withObservationTracking { store.config.vollbild } onChange: { [weak self] in
            Task { @MainActor in self?.vollbildBeobachten() }
        }
        if an != vollbildEinstellung {
            vollbildEinstellung = an
            vollbildSetzen(an)
        }
    }

    @objc private func vollbildUmschalten() {
        vollbildSetzen(!vollbild.aktiv)
    }

    private func vollbildSetzen(_ an: Bool) {
        guard an != vollbild.aktiv, let deck = fenster as? Deckfenster else { return }
        // Vollbild geht vom normalen Fenster aus.
        if an {
            // In dieser Reihenfolge: Ohne verdeckte Menüleiste heftet sich das Deck sonst wieder an.
            menueleisteSetzen(false)
            anheftungLoesen()
        }
        if an {
            vorDemVollbild = vorDemBearbeiten ?? deck.frame
            // Die Vollbildgröße soll nicht als Fensterlage gemerkt werden.
            deck.setFrameAutosaveName("")
            vollbild.aktiv = true
            deck.vollbild = true
            if let titelleiste, let i = deck.titlebarAccessoryViewControllers.firstIndex(of: titelleiste) {
                deck.removeTitlebarAccessoryViewController(at: i)
            }
            deck.styleMask = [.borderless, .nonactivatingPanel]
            ebeneSetzen()
            fuellen()
        } else {
            vollbild.aktiv = false
            deck.vollbild = false
            deck.styleMask = [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel]
            if let titelleiste { deck.addTitlebarAccessoryViewController(titelleiste) }
            deck.title = grundtitel + " · " + store.config.layout.name
            ebeneSetzen()
            if let alt = vorDemVollbild { deck.setFrame(alt, display: true) }
            deck.setFrameAutosaveName("TouchDeck.Fenster")
            formatSetzen(store.gezeigt.format ?? "8:3")
            aufBildschirm()
            menueleisteSetzen(store.config.ohneMenueleiste)
        }
        deck.orderFrontRegardless()
        anheftungAbgleichen()
    }

    // MARK: Menüleiste verdecken

    private func menueleisteBeobachten() {
        let an = withObservationTracking { store.config.ohneMenueleiste } onChange: { [weak self] in
            Task { @MainActor in self?.menueleisteBeobachten() }
        }
        menueleisteSetzen(an)
    }

    /// Anders als im Vollbild bleibt das Fenster, wie es ist; es liegt nur über der Menüleiste.
    private func menueleisteSetzen(_ an: Bool) {
        guard an != verdeckt, !vollbild.aktiv, let deck = fenster as? Deckfenster else { return }
        if an { anheftungLoesen() }
        verdeckt = an
        // Sonst schöbe macOS das Fenster wieder unter die Menüleiste.
        deck.vollbild = an
        ebeneSetzen()
        if an {
            vorDemVerdecken = vorDemBearbeiten ?? deck.frame
            deck.setFrameAutosaveName("")
            fuellen()
        } else {
            if let alt = vorDemVerdecken { deck.setFrame(alt, display: true) }
            deck.setFrameAutosaveName("TouchDeck.Fenster")
            formatSetzen(store.gezeigt.format ?? "8:3")
        }
        deck.orderFrontRegardless()
        anheftungAbgleichen()
    }

    @objc private func menueleisteUmschalten() {
        if vollbild.aktiv { vollbildSetzen(false) }
        store.aendern { $0.ohneMenueleiste.toggle() }
    }

    // MARK: An den Bildschirmrand heften

    private func anheftungEinrichten() {
        anheftung.schirm = { [weak self] in
            guard let self else { return nil }
            // Eingefahren hat das Fenster keinen Bildschirm; dann zählt, wo es zuletzt lag.
            let mitte = NSPoint(x: self.fenster.frame.midX, y: self.fenster.frame.midY)
            return TouchEingabe.schirm(self.store.config.bildschirm ?? "") ?? self.fenster.screen
                ?? NSScreen.screens.first { $0.frame.contains(mitte) } ?? NSScreen.main
        }
        anheftung.gehalten = { [weak self] in
            guard let self else { return false }
            // Nach einem Tipper springt der Zeiger zurück; am Touchscreen bleibt das Deck deshalb noch etwas offen.
            return self.editor.aktiv || Tippen.empfaenger != nil && self.fenster.isKeyWindow
                || Date().timeIntervalSince(self.touch.zuletztBeruehrt) < 8
        }
        anheftung.vorEinfahren = { Tippen.beenden() }
        anheftung.animiert = { [store] in store.config.animationen }
        anheftungBeobachten()
    }

    private func anheftungBeobachten() {
        withObservationTracking { _ = store.config.angeheftet } onChange: { [weak self] in
            Task { @MainActor in self?.anheftungBeobachten() }
        }
        anheftungAbgleichen()
    }

    /// Vollbild und verdeckte Menüleiste füllen den Bildschirm und gehen deshalb vor.
    private func anheftungAbgleichen() {
        let soll = vollbild.aktiv || verdeckt ? nil : store.config.angeheftet
        guard soll != anheftung.rand, let deck = fenster as? Deckfenster else { return }
        guard let soll else {
            anheftungLoesen()
            formatSetzen(store.gezeigt.format ?? "8:3")
            return aufBildschirm()
        }
        if !anheftung.aktiv {
            vorDemAnheften = vorDemBearbeiten ?? deck.frame
            // Die Lage am Rand soll nicht als Fensterlage gemerkt werden.
            deck.setFrameAutosaveName("")
            deck.angeheftet = true
            // Das Deck erscheint auf dem Schreibtisch, auf dem gerade gearbeitet wird, auch neben Vollbildprogrammen.
            deck.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        }
        anheftung.anheften(an: soll)
        ebeneSetzen()
    }

    /// Zurück zum normalen Fenster an seinem alten Platz; die Einstellung bleibt.
    private func anheftungLoesen() {
        guard anheftung.aktiv, let deck = fenster as? Deckfenster else { return }
        anheftung.loesen()
        deck.angeheftet = false
        deck.collectionBehavior = []
        if let alt = vorDemAnheften {
            // Beim Bearbeiten bleibt das Fenster groß; an den alten Platz geht es danach.
            if vorDemBearbeiten != nil { vorDemBearbeiten = alt } else { deck.setFrame(alt, display: true) }
        }
        vorDemAnheften = nil
        deck.setFrameAutosaveName("TouchDeck.Fenster")
        ebeneSetzen()
    }

    private func anheftenMenue() -> NSMenuItem {
        let gewaehlt = store.config.angeheftet
        func punkt(_ titel: String, _ rand: Bildschirmrand?) -> NSMenuItem {
            Punkt(titel, an: gewaehlt == rand) { [weak self] in self?.anheften(rand) }
        }
        return Punkt.unter("An den Bildschirmrand heften",
                           [punkt("Aus", nil), .separator()] + Bildschirmrand.allCases.map { punkt($0.name, $0) })
    }

    /// Aus dem Menü gewählt soll es sofort gelten; was den Bildschirm füllt, geht dafür aus.
    private func anheften(_ rand: Bildschirmrand?) {
        if rand != nil { vollbildSetzen(false) }
        store.aendern {
            $0.angeheftet = rand
            if rand != nil { $0.ohneMenueleiste = false }
        }
    }

    private func fuellen() {
        guard let schirm = TouchEingabe.schirm(store.config.bildschirm ?? "") ?? fenster.screen ?? NSScreen.main else { return }
        fenster.setFrame(schirm.frame, display: true)
    }

    private func beendenMenue() {
        let menue = NSMenu()
        menue.addItem(Punkt("Vollbild verlassen (nur jetzt)") { [weak self] in self?.vollbildSetzen(false) })
        if store.config.vollbild {
            menue.addItem(Punkt("Vollbild dauerhaft ausschalten") { [weak self] in
                self?.store.aendern { $0.vollbild = false }
                self?.vollbildSetzen(false)
            })
        } else {
            menue.addItem(Punkt("Immer im Vollbild starten") { [weak self] in self?.store.aendern { $0.vollbild = true } })
        }
        aufklappen(menue)
    }

    /// Das Menü der Titel- und Menüleiste; „Vollbild“ und „Bearbeiten“ haben in der Leiste eigene Knöpfe.
    private func vollbildMenue() {
        let menue = NSMenu()
        menuNeedsUpdate(menue)
        for punkt in menue.items where [#selector(vollbildUmschalten), #selector(layoutBearbeiten)].contains(punkt.action) {
            menue.removeItem(punkt)
        }
        aufklappen(menue)
    }

    /// Wie beim Menü der Titelleiste: nicht über den rechten Rand hinaus öffnen.
    private func aufklappen(_ menue: NSMenu) {
        menue.update()
        var ort = NSEvent.mouseLocation
        if let platz = fenster.screen?.visibleFrame { ort.x = min(ort.x, platz.maxX - menue.size.width - 100) }
        menue.popUp(positioning: nil, at: ort, in: nil)
    }

    /// Ohne Hauptmenü gäbe es in Eingabefeldern kein ⌘V, ⌘C oder ⌘A.
    private func hauptmenueAnlegen() {
        let bearbeiten = NSMenu(title: "Bearbeiten")
        bearbeiten.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        bearbeiten.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        bearbeiten.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        bearbeiten.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        bearbeiten.addItem(withTitle: "Fenster schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // Das erste Menü trägt den Programmnamen.
        let programm = NSMenu()
        programm.addItem(withTitle: "TouchDeck ausblenden", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        programm.addItem(.separator())
        programm.addItem(withTitle: "TouchDeck beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let menue = NSMenu()
        for untermenue in [programm, bearbeiten] {
            let punkt = NSMenuItem()
            punkt.submenu = untermenue
            menue.addItem(punkt)
        }
        // Ein Klick auf die Version in der Mac-Menüleiste führt zu den Neuerungen.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let neues = NSMenu(title: "Version \(version)")
        neues.addItem(withTitle: "Was ist neu …", action: #selector(neuesZeigen), keyEquivalent: "").target = self
        let punkt = NSMenuItem()
        punkt.submenu = neues
        menue.addItem(punkt)
        NSApp.mainMenu = menue
    }

    func applicationWillTerminate(_ notification: Notification) {
        touch.beenden()
    }

    @objc private func beenden() {
        NSApp.terminate(nil)
    }
}

/// Menüpunkt mit eigener Aktion.
final class Punkt: NSMenuItem {
    private var tun: () -> Void = {}

    init(_ titel: String, an: Bool = false, _ tun: @escaping () -> Void) {
        super.init(title: titel, action: #selector(ausfuehren), keyEquivalent: "")
        self.tun = tun
        target = self
        state = an ? .on : .off
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    @objc private func ausfuehren() { tun() }

    static func unter(_ titel: String, _ punkte: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: titel, action: nil, keyEquivalent: "")
        let menue = NSMenu()
        punkte.forEach(menue.addItem)
        item.submenu = menue
        return item
    }
}
