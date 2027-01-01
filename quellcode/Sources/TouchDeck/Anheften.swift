import AppKit

/// Seite des Bildschirms, an der das Deck angeheftet ist.
enum Bildschirmrand: String, Codable, CaseIterable, Sendable {
    case links, rechts, oben, unten

    var name: String { rawValue.capitalized }
    var senkrecht: Bool { self == .links || self == .rechts }
}

/// Reine Rechnung, ohne Fenster: wo Deck und Lasche am Rand liegen.
enum Randlage {
    /// Dicke und Länge der Lasche, die vom eingefahrenen Deck übrig bleibt.
    static let lasche = (dicke: CGFloat(14), laenge: CGFloat(96))

    /// Ausgefahrenes Deck: bündig am Rand, entlang des Randes dort, wo es zuletzt lag.
    static func offen(_ fenster: CGRect, _ rand: Bildschirmrand, in platz: CGRect) -> CGRect {
        buendig(fenster.size, mitte: CGPoint(x: fenster.midX, y: fenster.midY), rand, in: platz)
    }

    /// Die Lasche sitzt mittig zum Deck.
    static func lasche(zu fenster: CGRect, _ rand: Bildschirmrand, in platz: CGRect) -> CGRect {
        let groesse = rand.senkrecht ? CGSize(width: lasche.dicke, height: lasche.laenge)
            : CGSize(width: lasche.laenge, height: lasche.dicke)
        return buendig(groesse, mitte: CGPoint(x: fenster.midX, y: fenster.midY), rand, in: platz)
    }

    /// Eingefahrenes Deck: ganz außerhalb des Bildschirms. `nil`, wenn dort ein anderer Bildschirm
    /// anschließt – das Deck flöge sonst quer über den Nachbarn.
    static func draussen(_ offen: CGRect, _ rand: Bildschirmrand, schirm: CGRect, nachbarn: [CGRect]) -> CGRect? {
        var r = offen
        switch rand {
        case .links: r.origin.x = schirm.minX - r.width
        case .rechts: r.origin.x = schirm.maxX
        case .oben: r.origin.y = schirm.maxY
        case .unten: r.origin.y = schirm.minY - r.height
        }
        return nachbarn.contains { $0.intersects(r) } ? nil : r
    }

    private static func buendig(_ groesse: CGSize, mitte: CGPoint, _ rand: Bildschirmrand, in platz: CGRect) -> CGRect {
        /// Hält eine Strecke im Platz; ist sie länger, beginnt sie am Anfang.
        func halten(_ wert: CGFloat, _ laenge: CGFloat, _ von: CGFloat, _ bis: CGFloat) -> CGFloat {
            max(von, min(wert, bis - laenge)).rounded()
        }
        var ort = CGPoint(x: halten(mitte.x - groesse.width / 2, groesse.width, platz.minX, platz.maxX),
                          y: halten(mitte.y - groesse.height / 2, groesse.height, platz.minY, platz.maxY))
        switch rand {
        case .links: ort.x = platz.minX
        case .rechts: ort.x = platz.maxX - groesse.width
        case .oben: ort.y = platz.maxY - groesse.height
        case .unten: ort.y = platz.minY
        }
        return CGRect(origin: ort, size: groesse)
    }
}

/// Hält das Deck am Bildschirmrand: Eingefahren bleibt nur eine Lasche; berührt der Zeiger sie, fährt das Deck
/// herein und verschwindet wieder, sobald der Zeiger es verlässt.
@MainActor
final class Anheftung {
    private(set) var rand: Bildschirmrand?
    private(set) var offen = true
    var aktiv: Bool { rand != nil }

    /// Bildschirm, an dessen Rand das Deck gehört.
    var schirm: () -> NSScreen? = { NSScreen.main }
    /// Gründe, offen zu bleiben, etwa Bearbeiten oder eine Texteingabe.
    var gehalten: () -> Bool = { false }
    /// Wird vor dem Einfahren gerufen.
    var vorEinfahren: () -> Void = {}
    var animiert: () -> Bool = { true }
    /// Zeigerposition und gedrückte Maustaste; austauschbar für Tests.
    var zeiger: () -> (ort: CGPoint, gedrueckt: Bool) = { (NSEvent.mouseLocation, NSEvent.pressedMouseButtons != 0) }

    private let fenster: NSWindow
    private let lasche = Laschenfenster()
    private var timer: Timer?
    /// Von Hand geöffnet bleibt das Deck offen, bis der Zeiger einmal darauf war.
    private var warDrin = false
    private var draussenSeit = 0
    /// Zählt die Bewegungen, damit eine überholte nichts mehr bewirkt.
    private var bewegung = 0
    private var inBewegung = false

    /// So viele Prüfungen in Folge muss der Zeiger draußen sein (zusammen etwa eine halbe Sekunde).
    private static let geduld = 4
    private static let pruefabstand = 0.12
    private static let dauer = 0.22

    init(fenster: NSWindow) {
        self.fenster = fenster
        lasche.beruehrt = { [weak self] in self?.ausfahren() }
    }

    /// Heftet an oder wechselt den Rand. Das Deck zeigt sich kurz dort und fährt dann von selbst ein.
    func anheften(an neu: Bildschirmrand) {
        rand = neu
        sofortOeffnen()
        warDrin = true
    }

    func loesen() {
        guard aktiv else { return }
        sofortOeffnen()
        rand = nil
        timer?.invalidate()
        timer = nil
    }

    /// Nach jeder Änderung von Größe oder Bildschirm.
    func ausrichten() {
        guard let lage = lage() else { return }
        abbrechen()
        fenster.setFrame(lage.offen, display: true)
        lasche.setFrame(lage.lasche, display: true)
    }

    /// Ohne Bewegung öffnen, wenn das Programm selbst das Deck braucht (Menü, Bearbeiten, Dock-Symbol).
    func sofortOeffnen() {
        guard aktiv else { return }
        offen = true
        ausrichten()
        lasche.orderOut(nil)
        fenster.orderFrontRegardless()
        beobachten(warDrin: false)
    }

    func ausfahren() {
        guard let rand, !offen, let lage = lage() else { return }
        offen = true
        lasche.orderOut(nil)
        if fenster.isMiniaturized { fenster.deminiaturize(nil) }
        fenster.setFrame(lage.draussen ?? lage.offen, display: true)
        fenster.alphaValue = lage.draussen == nil ? 0 : 1
        fenster.orderFrontRegardless()
        bewegen(nach: lage.offen, deckkraft: 1) {}
        lasche.zeichnen(rand)
        beobachten(warDrin: true)
    }

    func einfahren() {
        guard aktiv, offen, let lage = lage() else { return }
        vorEinfahren()
        offen = false
        timer?.invalidate()
        timer = nil
        bewegen(nach: lage.draussen ?? lage.offen, deckkraft: lage.draussen == nil ? 0 : 1) { [weak self] in
            self?.eingefahren(lage)
        }
    }

    private func eingefahren(_ lage: Lage) {
        fenster.orderOut(nil)
        // Unsichtbar zurück an den Rand, damit Größe und Lage auch für den Rest des Programms stimmen.
        fenster.alphaValue = 1
        fenster.setFrame(lage.offen, display: false)
        guard let rand else { return }
        lasche.zeichnen(rand)
        lasche.setFrame(lage.lasche, display: true)
        lasche.orderFrontRegardless()
    }

    // MARK: Lage

    private struct Lage { var offen, lasche: CGRect; var draussen: CGRect? }

    private func lage() -> Lage? {
        guard let rand, let schirm = schirm() else { return nil }
        let platz = schirm.visibleFrame
        let offen = Randlage.offen(fenster.frame, rand, in: platz)
        let nachbarn = NSScreen.screens.map(\.frame).filter { $0 != schirm.frame }
        return Lage(offen: offen, lasche: Randlage.lasche(zu: offen, rand, in: platz),
                    draussen: Randlage.draussen(offen, rand, schirm: schirm.frame, nachbarn: nachbarn))
    }

    // MARK: Bewegung

    private func bewegen(nach ziel: CGRect, deckkraft: CGFloat, danach: @escaping @MainActor () -> Void) {
        bewegung += 1
        let nummer = bewegung
        guard animiert(), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            fenster.setFrame(ziel, display: true)
            fenster.alphaValue = deckkraft
            return danach()
        }
        inBewegung = true
        NSAnimationContext.runAnimationGroup { k in
            k.duration = Self.dauer
            k.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fenster.animator().setFrame(ziel, display: true)
            fenster.animator().alphaValue = deckkraft
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.bewegung == nummer else { return }
                self.inBewegung = false
                danach()
            }
        }
    }

    /// Hält eine laufende Bewegung an; eine Änderung ohne Dauer ersetzt sie.
    private func abbrechen() {
        bewegung += 1
        guard inBewegung else { return }
        inBewegung = false
        NSAnimationContext.runAnimationGroup { k in
            k.duration = 0
            fenster.animator().setFrame(fenster.frame, display: false)
            fenster.animator().alphaValue = 1
        }
        // Wurde das Einfahren unterbrochen, ist das Deck noch zu sehen und gilt wieder als offen.
        if !offen {
            offen = true
            beobachten(warDrin: true)
        }
    }

    // MARK: Zeiger

    /// Nur im Grundmodus der Ereignisschleife: Solange ein Menü oder Dialog offen ist, fährt nichts ein.
    private func beobachten(warDrin: Bool) {
        self.warDrin = warDrin
        draussenSeit = 0
        timer?.invalidate()
        let t = Timer(timeInterval: Self.pruefabstand, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pruefen() }
        }
        RunLoop.main.add(t, forMode: .default)
        timer = t
    }

    func pruefen() {
        guard aktiv, offen, !inBewegung, !NSApp.isHidden else { return }
        // Über den roten oder gelben Knopf geschlossen: dann bleibt die Lasche.
        if !fenster.isVisible { return einfahren() }
        let (ort, gedrueckt) = zeiger()
        let flaechen = [fenster.frame] + (fenster.childWindows ?? []).filter(\.isVisible).map(\.frame)
        if flaechen.contains(where: { $0.insetBy(dx: -8, dy: -8).contains(ort) }) {
            warDrin = true
            draussenSeit = 0
        } else if !warDrin || gedrueckt || gehalten() {
            draussenSeit = 0
        } else {
            draussenSeit += 1
            if draussenSeit >= Self.geduld { einfahren() }
        }
    }
}

/// Das kleine Rechteck am Rand. Liegt über allen Programmen und auf jedem Schreibtisch.
private final class Laschenfenster: NSPanel {
    var beruehrt: () -> Void = {}
    private let ansicht = Laschenansicht()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isRestorable = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = ansicht
        ansicht.beruehrt = { [weak self] in self?.beruehrt() }
    }

    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func zeichnen(_ rand: Bildschirmrand) {
        ansicht.rand = rand
        ansicht.needsDisplay = true
    }
}

private final class Laschenansicht: NSView {
    var beruehrt: () -> Void = {}
    var rand = Bildschirmrand.rechts

    override init(frame: NSRect) {
        super.init(frame: frame)
        // `inVisibleRect` folgt der Größe von selbst.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("TouchDeck einblenden")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { beruehrt() }
    override func mouseDown(with event: NSEvent) { beruehrt() }
    override func accessibilityPerformPress() -> Bool {
        beruehrt()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Über den Rand hinaus gezeichnet, damit nur die inneren Ecken rund sind.
        let radius: CGFloat = 6
        var r = bounds
        switch rand {
        case .links: r.origin.x -= radius; r.size.width += radius
        case .rechts: r.size.width += radius
        case .oben: r.size.height += radius
        case .unten: r.origin.y -= radius; r.size.height += radius
        }
        let form = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        NSColor(white: 0.12, alpha: 0.9).setFill()
        form.fill()
        NSColor(white: 1, alpha: 0.3).setStroke()
        form.stroke()
        // Griffstrich in der Mitte.
        let griff = rand.senkrecht ? NSSize(width: 3, height: 32) : NSSize(width: 32, height: 3)
        let strich = NSRect(x: bounds.midX - griff.width / 2, y: bounds.midY - griff.height / 2, width: griff.width, height: griff.height)
        NSColor(white: 1, alpha: 0.65).setFill()
        NSBezierPath(roundedRect: strich, xRadius: 1.5, yRadius: 1.5).fill()
    }
}
