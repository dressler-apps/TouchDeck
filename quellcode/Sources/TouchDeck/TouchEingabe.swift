import AppKit
import IOKit.hid
import Observation

/// macOS kennt keine Touch-Bildschirme: Es nimmt das Display als Maus und legt die Berührung auf den falschen Monitor.
/// Deshalb liest TouchDeck das Gerät selbst, sperrt es für macOS und klickt an der richtigen Stelle.
/// Braucht „Eingabeüberwachung“ und „Bedienungshilfen“. Das Gerät wird auf bis zu 10 Finger umgeschaltet;
/// Fader bekommen jeden Finger direkt, daneben arbeitet ein Finger als Maus (macOS hat nur einen Zeiger).
@MainActor @Observable
final class TouchEingabe {
    static let aktuell = TouchEingabe()

    /// Das erprobte Gerät (Goodix im T16PB): seine Berichte werden direkt gelesen, alle anderen Touchscreens
    /// über die Angaben, die sie selbst zu ihren Feldern machen.
    static let bekannt = (hersteller: 0x27c6, produkt: 0x0529, schirm: "T16PB")

    /// Name des gewählten Bildschirms, leer: keiner gewählt.
    @ObservationIgnored var bildschirmName: () -> String = { "" }
    /// Name des gefundenen Touch-Geräts.
    private(set) var geraetName: String?
    private(set) var darfLesen = true
    private(set) var darfKlicken = true
    var freigabeFehlt: Bool { geraetName != nil && !(darfLesen && darfKlicken) }
    private var manager: IOHIDManager?
    private var direkt = false
    private struct Fingerfelder { var tip, x, y: IOHIDElement; var nummer: IOHIDElement? }
    private var felder: [(finger: [Fingerfelder], anzahl: IOHIDElement?, geraet: IOHIDDevice)] = []
    private var gedrueckt = false
    private var punkt = CGPoint.zero
    /// Zeigerposition vor der Berührung.
    private var zeigerVorher: CGPoint?
    private var letzterTipp = (zeit: Date.distantPast, punkt: CGPoint.zero)
    private var klicks: Int64 = 1
    private var gefragt = false
    /// Warum das Display noch nicht übernommen ist; `nil`, wenn alles läuft oder keines angeschlossen ist.
    private(set) var hindernis: (text: String, einstellung: String)? {
        didSet { if oldValue?.text != hindernis?.text { NSLog("Touch: %@", hindernis?.text ?? "bereit") } }
    }

    func einstellungenOeffnen() {
        guard let h = hindernis,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + h.einstellung) else { return }
        NSWorkspace.shared.open(url)
    }
    @ObservationIgnored private var warten: Task<Void, Never>?
    /// Was jeder aufliegende Finger gerade bedient.
    private var finger: [Int: Rolle] = [:]
    /// Letzte Berührung; nach jeder springt der Zeiger an seinen alten Platz zurück.
    @ObservationIgnored private(set) var zuletztBeruehrt = Date.distantPast
    private enum Rolle { case maus, ziel(TouchZug), ohne }

    struct Kontakt: Equatable {
        var nummer: Int
        var gedrueckt: Bool
        var u: Double
        var v: Double
    }

    /// Rohwerte eines Berichts, Lage als Anteil 0…1 im Raster des Panels. `nil`: kein Berührungsbericht.
    /// Kennung 13 (Mehrfinger): 10 Plätze zu 5 Byte (Flag und Nummer, X, Y), dann die Anzahl.
    /// Kennung 5 (Maus): Tasten, X, Y.
    nonisolated static func bericht(_ b: [UInt8]) -> [Kontakt]? {
        func kontakt(_ nummer: Int, _ gedrueckt: Bool, ab i: Int) -> Kontakt {
            let x = Int(b[i]) | Int(b[i + 1]) << 8, y = Int(b[i + 2]) | Int(b[i + 3]) << 8
            return Kontakt(nummer: nummer, gedrueckt: gedrueckt, u: min(Double(x) / 16383, 1), v: min(Double(y) / 9599, 1))
        }
        if b.count >= 6, b[0] == 5 { return [kontakt(0, b[1] & 1 != 0, ab: 2)] }
        guard b.count >= 52, b[0] == 13 else { return nil }
        return (0..<min(Int(b[51]), 10)).map { let i = 1 + 5 * $0; return kontakt(Int(b[i] >> 4), b[i] & 1 != 0, ab: i + 1) }
    }

    /// Lage auf dem Bildschirm, passend zu dessen Drehung.
    nonisolated static func lage(u: Double, v: Double, drehung: Double, in r: CGRect) -> CGPoint {
        let (x, y): (Double, Double) = switch Int(drehung.rounded()) {
        case 90: (1 - v, u)
        case 180: (1 - u, 1 - v)
        case 270: (v, 1 - u)
        default: (u, v)
        }
        // Knapp innerhalb bleiben, sonst landet der rechte Rand auf dem Nachbarmonitor.
        return CGPoint(x: r.minX + min(x * r.width, r.width - 1), y: r.minY + min(y * r.height, r.height - 1))
    }

    /// Beginnt, sobald Touchscreen, Bildschirm und beide Freigaben da sind; fragt bis dahin immer wieder nach.
    func starten() {
        warten?.cancel()
        warten = Task { [weak self] in
            while !Task.isCancelled, let self, !self.oeffnen() { try? await Task.sleep(for: .seconds(3)) }
        }
    }

    /// Nach einer anderen Bildschirmwahl von vorn.
    func neuStarten() {
        mehrfinger(false)
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        }
        (manager, felder, hindernis, finger, gedrueckt) = (nil, [], nil, [:], false)
        starten()
    }

    /// Erst das bekannte Gerät, sonst jeder Touchscreen.
    private static func suchen() -> (hersteller: Int, produkt: Int, name: String)? {
        let filter: [[String: Int]] = [
            [kIOHIDVendorIDKey: bekannt.hersteller, kIOHIDProductIDKey: bekannt.produkt],
            [kIOHIDDeviceUsagePageKey: kHIDPage_Digitizer, kIOHIDDeviceUsageKey: kHIDUsage_Dig_TouchScreen],
        ]
        for f in filter {
            let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
            IOHIDManagerSetDeviceMatching(m, f as CFDictionary)
            guard let g = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.first,
                  let h = IOHIDDeviceGetProperty(g, kIOHIDVendorIDKey as CFString) as? Int,
                  let p = IOHIDDeviceGetProperty(g, kIOHIDProductIDKey as CFString) as? Int else { continue }
            return (h, p, IOHIDDeviceGetProperty(g, kIOHIDProductKey as CFString) as? String ?? "Touchscreen")
        }
        return nil
    }

    static var istBekanntAngeschlossen: Bool {
        suchen().map { $0.hersteller == bekannt.hersteller && $0.produkt == bekannt.produkt } == true
    }

    private func oeffnen() -> Bool {
        // Ohne Touch-Display keine Rückfragen.
        let gefunden = Self.suchen()
        if geraetName != gefunden?.name { geraetName = gefunden?.name }
        guard let gefunden else { hindernis = nil; return false }
        // Ohne Bildschirm wüsste niemand, wohin eine Berührung gehört: dann macOS das Gerät lassen.
        guard bildschirm != nil else {
            hindernis = bildschirmName().isEmpty ? ("Bildschirm wählen", "") : nil
            return false
        }
        let lesen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let klicken = CGPreflightPostEventAccess()
        if darfLesen != lesen { darfLesen = lesen }
        if darfKlicken != klicken { darfKlicken = klicken }
        // Ohne beide Freigaben nicht sperren, sonst reagiert das Display gar nicht mehr.
        guard darfLesen, darfKlicken else {
            hindernis = darfLesen ? ("Bedienungshilfen fehlen", "Privacy_Accessibility")
                : ("Eingabeüberwachung fehlt", "Privacy_ListenEvent")
            if !gefragt {
                gefragt = true
                if !darfLesen { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
                if !darfKlicken { CGRequestPostEventAccess() }
            }
            return false
        }
        direkt = gefunden.hersteller == Self.bekannt.hersteller && gefunden.produkt == Self.bekannt.produkt
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: gefunden.hersteller,
                                          kIOHIDProductIDKey: gefunden.produkt] as CFDictionary)
        IOHIDManagerRegisterInputReportCallback(m, { kontext, _, absender, _, _, daten, laenge in
            guard let kontext else { return }
            let bytes = Array(UnsafeBufferPointer(start: daten, count: laenge))
            MainActor.assumeIsolated {
                let selbst = Unmanaged<TouchEingabe>.fromOpaque(kontext).takeUnretainedValue()
                if let kontakte = selbst.direkt ? TouchEingabe.bericht(bytes) : selbst.gelesen(von: absender) {
                    selbst.verarbeiten(kontakte)
                }
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        // commonModes: sonst kommt während offener Menüs nichts an.
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let ergebnis = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard ergebnis == kIOReturnSuccess else {
            hindernis = (String(format: "Bitte TouchDeck neu starten (%08x)", UInt32(bitPattern: ergebnis)), "Privacy_ListenEvent")
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            return false
        }
        manager = m
        hindernis = nil
        NSLog("Touch: Display übernommen")
        mehrfinger(true)
        // Nach Aus- und Einstecken wieder umschalten.
        IOHIDManagerRegisterDeviceMatchingCallback(m, { kontext, _, _, _ in
            guard let kontext else { return }
            MainActor.assumeIsolated {
                Unmanaged<TouchEingabe>.fromOpaque(kontext).takeUnretainedValue().mehrfinger(true)
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        return true
    }

    /// Mehrfinger ein- oder ausschalten. Bekanntes Gerät: Bericht 33 (2 = Mehrfinger, 0 = Maus); andere über
    /// das Feld „Device Mode“, das Touchscreens dafür vorsehen.
    private func mehrfinger(_ an: Bool) {
        guard let manager, let geraete = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return }
        if !an { felder = [] }
        for g in geraete {
            let elemente = IOHIDDeviceCopyMatchingElements(g, nil, 0) as? [IOHIDElement] ?? []
            if direkt {
                if IOHIDDeviceGetProperty(g, kIOHIDPrimaryUsagePageKey as CFString) as? Int == kHIDPage_Digitizer {
                    let bericht: [UInt8] = [33, an ? 2 : 0, 0]
                    IOHIDDeviceSetReport(g, kIOHIDReportTypeFeature, 33, bericht, bericht.count)
                }
                continue
            }
            for e in elemente where IOHIDElementGetType(e) == kIOHIDElementTypeFeature
                && IOHIDElementGetUsagePage(e) == kHIDPage_Digitizer && IOHIDElementGetUsage(e) == 0x52 {
                IOHIDDeviceSetValue(g, e, IOHIDValueCreateWithIntegerValue(nil, e, 0, an ? 2 : 0))
            }
            if an { merken(g, elemente) }
        }
    }

    /// Je Finger eine Gruppe aus Berührung, X und Y.
    private func merken(_ g: IOHIDDevice, _ elemente: [IOHIDElement]) {
        var gruppen: [IOHIDElementCookie: [UInt32: IOHIDElement]] = [:]
        var anzahl: IOHIDElement?
        for e in elemente where IOHIDElementGetType(e).rawValue <= kIOHIDElementTypeInput_Axis.rawValue {
            let seite = Int(IOHIDElementGetUsagePage(e)), art = IOHIDElementGetUsage(e)
            if seite == kHIDPage_Digitizer && art == 0x54 { anzahl = e }
            guard let eltern = IOHIDElementGetParent(e),
                  seite == kHIDPage_Digitizer && (art == 0x42 || art == 0x51)
                    || seite == kHIDPage_GenericDesktop && (art == 0x30 || art == 0x31) else { continue }
            gruppen[IOHIDElementGetCookie(eltern), default: [:]][art] = e
        }
        let finger = gruppen.sorted { $0.key < $1.key }.compactMap { _, f -> Fingerfelder? in
            guard let tip = f[0x42], let x = f[0x30], let y = f[0x31] else { return nil }
            return Fingerfelder(tip: tip, x: x, y: y, nummer: f[0x51])
        }
        felder.removeAll { $0.geraet == g }
        if !finger.isEmpty { felder.append((finger, anzahl, g)) }
    }

    private func gelesen(von absender: UnsafeMutableRawPointer?) -> [Kontakt]? {
        guard let f = felder.first(where: { Unmanaged.passUnretained($0.geraet).toOpaque() == absender }) else { return nil }
        func wert(_ e: IOHIDElement) -> Int? {
            var zeiger = Unmanaged.passUnretained(IOHIDValueCreateWithIntegerValue(nil, e, 0, 0))
            guard IOHIDDeviceGetValue(f.geraet, e, &zeiger) == kIOReturnSuccess else { return nil }
            return IOHIDValueGetIntegerValue(zeiger.takeUnretainedValue())
        }
        func anteil(_ e: IOHIDElement) -> Double {
            let von = IOHIDElementGetLogicalMin(e), bis = IOHIDElementGetLogicalMax(e)
            return min(max(Double((wert(e) ?? 0) - von) / Double(max(bis - von, 1)), 0), 1)
        }
        let anzahl = f.anzahl.flatMap(wert) ?? 0
        return f.finger.prefix(anzahl > 0 ? anzahl : f.finger.count).enumerated().map { i, k in
            Kontakt(nummer: k.nummer.flatMap(wert) ?? i, gedrueckt: wert(k.tip) == 1, u: anteil(k.x), v: anteil(k.y))
        }
    }

    /// Von Hand angestoßen: bei macOS anmelden und die passende Liste öffnen.
    func freigeben(lesen: Bool) {
        if lesen { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) } else { CGRequestPostEventAccess() }
        oeffnen(liste: lesen ? "Privacy_ListenEvent" : "Privacy_Accessibility")
    }

    private func oeffnen(liste: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + liste) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Veraltete Einträge (etwa von einer anders signierten Version) wirken eingeschaltet, gelten aber nicht.
    /// Entfernt nur die eigenen Einträge; nach dem Neustart fragt macOS neu.
    func freigabenZuruecksetzen(alle: Bool = false) {
        for dienst in alle ? ["All"] : ["ListenEvent", "PostEvent", "Accessibility"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", dienst, Bundle.main.bundleIdentifier ?? "com.haukedressler.touchdeck"]
            try? p.run()
            p.waitUntilExit()
        }
        neuerProgrammstart()
    }

    /// Eine neu erteilte Eingabeüberwachung gilt erst nach einem Neustart.
    func neuerProgrammstart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        guard (try? p.run()) != nil else { return }
        NSApp.terminate(nil)
    }

    /// Beim Beenden das Display so zurückgeben, wie es war.
    func beenden() {
        mehrfinger(false)
    }

    static func schirm(_ name: String) -> NSScreen? { NSScreen.screens.first { $0.localizedName == name } }

    private var bildschirm: CGDirectDisplayID? {
        Self.schirm(bildschirmName())?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private func verarbeiten(_ kontakte: [Kontakt]) {
        guard let id = bildschirm else { return }
        let rahmen = CGDisplayBounds(id), drehung = CGDisplayRotation(id)
        func ort(_ k: Kontakt) -> CGPoint { Self.lage(u: k.u, v: k.v, drehung: drehung, in: rahmen) }
        // Erst alle abgehobenen Finger (auch die, die nicht mehr gemeldet werden), dann die aufliegenden.
        let liegen = Set(kontakte.filter(\.gedrueckt).map(\.nummer))
        for (nummer, rolle) in finger where !liegen.contains(nummer) {
            let zuletzt = kontakte.first { $0.nummer == nummer }.map(ort)
            switch rolle {
            case .maus: mausLos(zuletzt ?? punkt)
            case .ziel(let zug): zug.ende(zuletzt)
            case .ohne: break
            }
            finger[nummer] = nil
        }
        if !liegen.isEmpty { zuletztBeruehrt = Date() }
        for k in kontakte where k.gedrueckt {
            let p = ort(k)
            switch finger[k.nummer] {
            case .maus: mausZiehen(p)
            case .ziel(let zug): zug.weiter(p)
            case .ohne: break
            case nil:
                if let zug = TouchZug(bei: p) {
                    finger[k.nummer] = .ziel(zug)
                } else if !gedrueckt {
                    finger[k.nummer] = .maus
                    mausDruecken(p)
                } else {
                    finger[k.nummer] = .ohne
                }
            }
        }
    }

    private func mausDruecken(_ ziel: CGPoint) {
        // Beim zweiten Tipper in Folge die eigene Zeigerposition nicht als „vorher“ merken.
        if zeigerVorher == nil { zeigerVorher = CGEvent(source: nil)?.location }
        let doppelt = Date().timeIntervalSince(letzterTipp.zeit) < NSEvent.doubleClickInterval
            && hypot(ziel.x - letzterTipp.punkt.x, ziel.y - letzterTipp.punkt.y) < 40
        klicks = doppelt ? klicks + 1 : 1
        letzterTipp = (Date(), ziel)
        maus(.mouseMoved, ziel)
        maus(.leftMouseDown, ziel)
        gedrueckt = true
        punkt = ziel
    }

    private func mausZiehen(_ ziel: CGPoint) {
        if ziel != punkt { maus(.leftMouseDragged, ziel) }
        punkt = ziel
    }

    private func mausLos(_ ziel: CGPoint) {
        maus(.leftMouseUp, ziel)
        gedrueckt = false
        zeigerZurueck()
    }

    private func maus(_ art: CGEventType, _ ort: CGPoint) {
        let e = CGEvent(mouseEventSource: nil, mouseType: art, mouseCursorPosition: ort, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: klicks)
        e?.post(tap: .cghidEventTap)
    }

    private func zeigerZurueck() {
        let tipp = letzterTipp.zeit
        // Kurz warten, bis der Klick angekommen ist.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, !self.gedrueckt, self.letzterTipp.zeit == tipp, let alt = self.zeigerVorher else { return }
            self.zeigerVorher = nil
            CGWarpMouseCursorPosition(alt)
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }
}
