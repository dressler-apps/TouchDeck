import Accelerate
import AVFoundation
import CoreAudio
import Observation
import os
import SwiftUI
import TouchDeckKit

/// Spektrum dessen, was Spotify gerade ausgibt. Der Ton wird nur dieser App abgegriffen (Core Audio, macOS
/// fragt beim ersten Mal nach „Systemaudio“), im Speicher ausgewertet und nirgends gespeichert.
@MainActor
final class Tonspektrum {
    nonisolated static let freigabeSchluessel = "freigabeTon"
    static let aktuell = Tonspektrum()
    nonisolated static let baender = 28

    private var zuschauer = 0
    private var abgriff: Abgriff?
    private var naechsterVersuch = Date.distantPast

    /// Letzter Stand je Band, 0…1.
    var werte: [Float] {
        guard let s = abgriff?.werte.withLock({ ($0.werte, $0.gehoert) }) else { return Array(repeating: 0, count: Self.baender) }
        if s.1 && !bestaetigt {
            bestaetigt = true
            UserDefaults.standard.set(true, forKey: Tonspektrum.freigabeSchluessel)
        }
        return s.0
    }
    private var bestaetigt = false

    /// Seit dem Start kam noch nie etwas anderes als Stille: fehlt vermutlich die Erlaubnis.
    var nurStille: Bool {
        guard let abgriff else { return false }
        return Date().timeIntervalSince(abgriff.seit) > 4 && !abgriff.werte.withLock { $0.gehoert }
    }

    func beginnen() {
        zuschauer += 1
        pruefen()
    }

    func beenden() {
        zuschauer = max(zuschauer - 1, 0)
        if zuschauer == 0 { abgriff = nil }
    }

    /// Gibt Spotify auf diesem Mac gerade überhaupt Ton aus? Spielt es auf einem anderen Gerät, nicht.
    var spotifyGibtTonAus: Bool { Abgriff.spotifySpielt() }

    /// Baut den Abgriff auf; nach Stille neu, weil ein neu gestartetes Spotify ein anderer Prozess ist.
    func pruefen() {
        guard zuschauer > 0, Date() >= naechsterVersuch, abgriff == nil || nurStille else { return }
        naechsterVersuch = Date() + 10
        abgriff = nil
        abgriff = Abgriff()
    }

    // MARK: Auswertung

    /// Musik wird zu den Höhen hin leiser; ohne Ausgleich sieht jedes Stück basslastig aus.
    nonisolated static func ausgleich(_ frequenz: Double) -> Float {
        Float(min(max(4 * log2(frequenz / 800), -12), 18))
    }

    /// Bänder gleichen Tonabstands von 40 Hz bis 16 kHz, 0…1 zwischen −60 und 0 dB, Höhen angehoben.
    nonisolated static func auswerten(_ proben: [Float], rate: Double) -> [Float] {
        let n = proben.count
        guard n >= 256, n & (n - 1) == 0, rate > 0,
              let fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(n))), radix: .radix2, ofType: DSPSplitComplex.self) else {
            return Array(repeating: 0, count: baender)
        }
        let fenster = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        let gefenstert = vDSP.multiply(proben, fenster)
        var reell = [Float](repeating: 0, count: n / 2), imaginaer = reell, betrag = reell
        reell.withUnsafeMutableBufferPointer { r in
            imaginaer.withUnsafeMutableBufferPointer { i in
                var teile = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                gefenstert.withUnsafeBytes { roh in
                    vDSP_ctoz(roh.bindMemory(to: DSPComplex.self).baseAddress!, 2, &teile, 1, vDSP_Length(n / 2))
                }
                fft.forward(input: teile, output: &teile)
                vDSP.absolute(teile, result: &betrag)
            }
        }
        let breite = rate / Double(n)
        return (0..<baender).map { b in
            func frequenz(_ i: Int) -> Double { 40 * pow(16_000 / 40, Double(i) / Double(baender)) }
            let von = min(max(Int(frequenz(b) / breite), 1), n / 2 - 1)
            let bis = min(max(Int(frequenz(b + 1) / breite), von + 1), n / 2)
            // Ein voller Sinus ergibt mit diesem Fenster n/2.
            let pegel = (betrag[von..<bis].max() ?? 0) / Float(n / 2)
            let db = 20 * log10(max(pegel, 1e-6)) + ausgleich((frequenz(b) * frequenz(b + 1)).squareRoot())
            return min(max((db + 60) / 60, 0), 1)
        }
    }
}

/// Ein laufender Abgriff; beim Freigeben wird alles wieder abgebaut.
fileprivate final class Abgriff: @unchecked Sendable {
    struct Stand {
        var werte = [Float](repeating: 0, count: Tonspektrum.baender)
        var proben: [Float] = []
        var gehoert = false
        var aufrufe = 0
        var spitze: Float = 0
    }

    let seit = Date()
    let werte = OSAllocatedUnfairLock(initialState: Stand())
    private var abgriff = AudioObjectID(kAudioObjectUnknown)
    private var geraet = AudioObjectID(kAudioObjectUnknown)
    private var ablauf: AudioDeviceIOProcID?

    private static func adresse(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func prozess(_ pid: pid_t) -> AudioObjectID? {
        var a = adresse(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var nummer = pid, objekt = AudioObjectID(kAudioObjectUnknown), g = UInt32(MemoryLayout<AudioObjectID>.size)
        let ok = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<pid_t>.size), &nummer, &g, &objekt)
        return ok == noErr && objekt != kAudioObjectUnknown ? objekt : nil
    }

    var beschreibungText: String { "Rate \(rate), Kanäle \(kanalzahl)" }
    private var rate = 0.0
    private var kanalzahl: UInt32 = 0

    static func spotifySpielt() -> Bool {
        spotifyProzesse().contains { objekt in
            var a = adresse(kAudioProcessPropertyIsRunningOutput)
            var an: UInt32 = 0, g = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(objekt, &a, 0, nil, &g, &an) == noErr && an != 0
        }
    }

    private static func spotifyProzesse() -> [AudioObjectID] {
        var a = adresse(kAudioHardwarePropertyProcessObjectList), groesse: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &groesse) == noErr else { return [] }
        var alle = [AudioObjectID](repeating: 0, count: Int(groesse) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &groesse, &alle) == noErr else { return [] }
        return alle.filter { objekt in
            var b = adresse(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var g = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(objekt, &b, 0, nil, &g, &name) == noErr, let name else { return false }
            return (name.takeRetainedValue() as String).hasPrefix(Spotify.kennung)
        }
    }

    /// Woran der Aufbau gescheitert ist; leer, wenn er läuft.
    private(set) var fehler = ""

    convenience init?() {
        self.init(prozesse: Self.spotifyProzesse())
    }

    init?(prozesse: [AudioObjectID]) {
        guard !prozesse.isEmpty else { return nil }
        let beschreibung = CATapDescription(stereoMixdownOfProcesses: prozesse)
        beschreibung.uuid = UUID()
        beschreibung.isPrivate = true
        beschreibung.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(beschreibung, &abgriff) == noErr else { return nil }

        var format = AudioStreamBasicDescription()
        var a = Self.adresse(kAudioTapPropertyFormat)
        var groesse = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        AudioObjectGetPropertyData(abgriff, &a, 0, nil, &groesse, &format)
        let rate = format.mSampleRate > 0 ? format.mSampleRate : 48_000
        (self.rate, kanalzahl) = (rate, format.mChannelsPerFrame)

        let sammel: [String: Any] = [
            kAudioAggregateDeviceNameKey: "TouchDeck Spektrum",
            kAudioAggregateDeviceUIDKey: "TouchDeck-Spektrum-" + beschreibung.uuid.uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: beschreibung.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true] as [String: Any]],
        ]
        guard AudioHardwareCreateAggregateDevice(sammel as CFDictionary, &geraet) == noErr else { return nil }

        let stand = werte
        let status = AudioDeviceCreateIOProcIDWithBlock(&ablauf, geraet, DispatchQueue(label: "TouchDeck.Spektrum")) { _, eingang, _, _, _ in
            let puffer = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: eingang))
            guard let erster = puffer.first, let daten = erster.mData else { return }
            let kanaele = max(Int(erster.mNumberChannels), 1)
            let anzahl = Int(erster.mDataByteSize) / MemoryLayout<Float>.size
            let zahlen = UnsafeBufferPointer(start: daten.assumingMemoryBound(to: Float.self), count: anzahl)
            // Ein Kanal genügt für die Anzeige.
            let neu = stride(from: 0, to: anzahl - kanaele + 1, by: kanaele).map { zahlen[$0] }
            let block: [Float]? = stand.withLock { s in
                s.proben += neu
                s.aufrufe += 1
                s.spitze = max(s.spitze, neu.max() ?? 0)
                if !s.gehoert { s.gehoert = neu.contains { $0 != 0 } }
                guard s.proben.count >= 2048 else { return nil }
                let b = Array(s.proben.suffix(2048))
                s.proben.removeAll(keepingCapacity: true)
                return b
            }
            guard let block else { return }
            let frisch = Tonspektrum.auswerten(block, rate: rate)
            // Sofort hoch, langsam herunter.
            stand.withLock { s in s.werte = zip(s.werte, frisch).map { max($1, $0 - 0.06) } }
        }
        guard status == noErr, let ablauf, AudioDeviceStart(geraet, ablauf) == noErr else { return nil }
    }

    deinit {
        if let ablauf {
            AudioDeviceStop(geraet, ablauf)
            AudioDeviceDestroyIOProcID(geraet, ablauf)
        }
        if geraet != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(geraet) }
        if abgriff != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(abgriff) }
    }
}

/// Balken über die Tonhöhen, tief links.
struct TonspektrumAnsicht: View {
    @Environment(\.u) private var u

    var body: some View {
        VStack(spacing: 0.6 * u) {
            Pegelbalken { Tonspektrum.aktuell.werte }
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                // Auch hier, damit ein neu gestartetes Spotify wieder gefunden wird.
                let _ = Tonspektrum.aktuell.pruefen()
                if Tonspektrum.aktuell.nurStille {
                    Text("Kein Signal. Berechtigungen prüfen ›").schrift(u, 1.5, .bold).foregroundStyle(Theme.orange)
                        .onTapGesture { Wirt.freigabenZeigen() }
                }
            }
        }
        .onAppear { Tonspektrum.aktuell.beginnen() }
        .onDisappear { Tonspektrum.aktuell.beenden() }
    }
}

extension Tonspektrum {
    /// Prüft den Abgriff mit einem eigenen, sehr leisen Ton. `nil`: Er ließ sich nicht aufbauen.
    /// Ohne die Erlaubnis für Systemaudio liefert macOS nur Stille.
    static func probe() async -> (gehoert: Bool, bericht: String) {
        let motor = AVAudioEngine()
        let rate = motor.outputNode.outputFormat(forBus: 0).sampleRate
        let quelle = testton(rate: rate)
        motor.attach(quelle)
        motor.connect(quelle, to: motor.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: max(rate, 44_100), channels: 2))
        guard (try? motor.start()) != nil else { return (false, "Testton ließ sich nicht abspielen") }
        defer { motor.stop() }
        try? await Task.sleep(for: .milliseconds(300))
        guard let eigener = Abgriff.prozess(getpid()) else { return (false, "eigener Ton-Prozess nicht gefunden") }
        guard let abgriff = Abgriff(prozesse: [eigener]) else { return (false, "Abgriff ließ sich nicht aufbauen") }
        try? await Task.sleep(for: .milliseconds(1500))
        let s = abgriff.werte.withLock { ($0.gehoert, $0.aufrufe, $0.spitze) }
        return (s.0, "Aufrufe \(s.1), Spitze \(s.2), \(abgriff.beschreibungText)")
    }

    /// Läuft auf dem Tonfaden, darf also an keinen Actor gebunden sein.
    private nonisolated static func testton(rate: Double) -> AVAudioSourceNode {
        let phase = OSAllocatedUnfairLock(initialState: 0.0)
        return AVAudioSourceNode { @Sendable _, _, anzahl, liste in
            for f in 0..<Int(anzahl) {
                let wert = phase.withLock { p in
                    p += 2 * .pi * 880 / max(rate, 1)
                    return Float(sin(p) * 0.004)
                }
                for puffer in UnsafeMutableAudioBufferListPointer(liste) {
                    puffer.mData?.assumingMemoryBound(to: Float.self)[f] = wert
                }
            }
            return noErr
        }
    }

}

/// Balken über die Tonhöhen, tief links. Sie zeichnen sich als eigene Ebenen im gemeinsamen Takt:
/// Über SwiftUI würde jedes Bild das ganze Fenster neu anordnen.
struct Pegelbalken: NSViewRepresentable {
    @Environment(\.u) private var u
    var werte: @MainActor () -> [Float]

    func makeNSView(context: Context) -> PegelAnsicht { PegelAnsicht() }

    func updateNSView(_ ansicht: PegelAnsicht, context: Context) {
        ansicht.lesen = werte
        ansicht.rundung = 0.8 * u
        ansicht.mindesthoehe = 0.5 * u
        ansicht.needsLayout = true
    }
}

final class PegelAnsicht: NSView, Getaktet {
    var lesen: (@MainActor () -> [Float])?
    var rundung: CGFloat = 0
    var mindesthoehe: CGFloat = 0
    /// Ein Verlauf über die ganze Fläche; die Balken schneiden ihn aus.
    private let farben = CAGradientLayer()
    private let maske = CALayer()
    private var gezeichnet: [Float] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        farben.colors = [0x0E7A38, 0x1ED760, 0x9CF7BC].map { NSColor(Color(hex: $0)).cgColor }
        farben.startPoint = CGPoint(x: 0.5, y: 0)
        farben.endPoint = CGPoint(x: 0.5, y: 1)
        farben.mask = maske
        layer?.addSublayer(farben)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        if window != nil { Takt.anmelden(self) } else { Takt.abmelden(self) }
    }

    override func layout() {
        super.layout()
        gezeichnet = []
        zeichnen()
    }

    func zeichnen() {
        let werte = lesen?() ?? []
        guard werte != gezeichnet, !bounds.isEmpty else { return }
        gezeichnet = werte
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        farben.frame = bounds
        maske.frame = bounds
        while (maske.sublayers?.count ?? 0) < werte.count {
            let balken = CALayer()
            balken.backgroundColor = NSColor.black.cgColor
            maske.addSublayer(balken)
        }
        let schritt = bounds.width / CGFloat(max(werte.count, 1))
        for (i, balken) in (maske.sublayers ?? []).enumerated() {
            balken.isHidden = i >= werte.count
            guard i < werte.count else { continue }
            balken.cornerRadius = min(schritt * 0.25, rundung)
            balken.frame = CGRect(x: CGFloat(i) * schritt + schritt * 0.14, y: 0,
                                  width: schritt * 0.72, height: max(bounds.height * CGFloat(werte[i]), mindesthoehe))
        }
        CATransaction.commit()
    }
}
