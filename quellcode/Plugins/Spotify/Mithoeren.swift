import AVFoundation
import Observation
import os
import SwiftUI
import TouchDeckKit

/// Pegel aus dem Mikrofon, für Musik, die im selben Raum auf einem anderen Gerät läuft. Nur auf Wunsch,
/// nur solange die Anzeige zu sehen ist; der Ton wird im Speicher ausgewertet und nirgends gespeichert.
@MainActor @Observable
final class Mithoeren {
    static let aktuell = Mithoeren()

    static let anSchluessel = "mikrofonPegel"
    private static let geraetSchluessel = "mikrofonGeraet"

    private(set) var an = UserDefaults.standard.bool(forKey: Mithoeren.anSchluessel)
    private(set) var geraetName = ""
    private(set) var verweigert = false

    @ObservationIgnored private var zuschauer = 0
    @ObservationIgnored private var aufnahme: Aufnahme?

    var werte: [Float] { aufnahme?.werte ?? Array(repeating: 0, count: Tonspektrum.baender) }

    func schalten(_ neu: Bool) {
        an = neu
        UserDefaults.standard.set(neu, forKey: Self.anSchluessel)
        Task { await pruefen() }
    }

    func beginnen() {
        zuschauer += 1
        Task { await pruefen() }
    }

    func beenden() {
        zuschauer = max(zuschauer - 1, 0)
        if zuschauer == 0 { aufnahme = nil }
    }

    /// Reihum das nächste Mikrofon.
    func wechseln() {
        let alle = Self.mikrofone()
        guard alle.count > 1 else { return }
        let jetzt = alle.firstIndex { $0.localizedName == geraetName } ?? 0
        UserDefaults.standard.set(alle[(jetzt + 1) % alle.count].uniqueID, forKey: Self.geraetSchluessel)
        aufnahme = nil
        Task { await pruefen() }
    }

    private static func mikrofone() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    private func pruefen() async {
        guard an, zuschauer > 0 else { aufnahme = nil; return }
        let erlaubt = await AVCaptureDevice.requestAccess(for: .audio)
        verweigert = !erlaubt
        // Während der Frage kann sich die Lage geändert haben.
        guard erlaubt, an, zuschauer > 0, aufnahme == nil else { return }
        let gewaehlt = UserDefaults.standard.string(forKey: Self.geraetSchluessel)
        guard let geraet = Self.mikrofone().first(where: { $0.uniqueID == gewaehlt }) ?? AVCaptureDevice.default(for: .audio) else { return }
        geraetName = geraet.localizedName
        aufnahme = Aufnahme(geraet)
    }
}

private final class Aufnahme: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private struct Stand {
        var werte = [Float](repeating: 0, count: Tonspektrum.baender)
        var proben: [Float] = []
        /// Lauteste Probe der letzten Zeit; danach richtet sich die Verstärkung.
        var spitze: Float = 0
    }

    private let stand = OSAllocatedUnfairLock(initialState: Stand())
    private let sitzung = AVCaptureSession()
    private let reihe = DispatchQueue(label: "TouchDeck.Mikrofon")

    var werte: [Float] { stand.withLock { $0.werte } }

    init?(_ geraet: AVCaptureDevice) {
        super.init()
        guard let eingang = try? AVCaptureDeviceInput(device: geraet), sitzung.canAddInput(eingang) else { return nil }
        let ausgang = AVCaptureAudioDataOutput()
        ausgang.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 1,
        ]
        ausgang.setSampleBufferDelegate(self, queue: reihe)
        guard sitzung.canAddOutput(ausgang) else { return nil }
        sitzung.addInput(eingang)
        sitzung.addOutput(ausgang)
        // Starten dauert spürbar, also nicht auf dem Hauptfaden.
        reihe.async { [self] in sitzung.startRunning() }
    }

    /// Beim Freigeben wird die Aufnahme beendet.
    deinit {
        let sitzung = sitzung
        if sitzung.isRunning { sitzung.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput probe: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(probe), let format = CMSampleBufferGetFormatDescription(probe),
              let art = CMAudioFormatDescriptionGetStreamBasicDescription(format) else { return }
        var zahlen = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size)
        let status = zahlen.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
        }
        guard status == noErr else { return }
        let rate = art.pointee.mSampleRate
        let neu = zahlen
        let fertig: ([Float], Float)? = stand.withLock { s in
            s.proben += neu
            guard s.proben.count >= 2048 else { return nil }
            let b = Array(s.proben.suffix(2048))
            s.proben.removeAll(keepingCapacity: true)
            s.spitze = max(b.map(abs).max() ?? 0, s.spitze * 0.98)
            return (b, Mithoeren.verstaerkung(spitze: s.spitze))
        }
        guard let (roh, mal) = fertig else { return }
        let frisch = Tonspektrum.auswerten(roh.map { $0 * mal }, rate: rate)
        stand.withLock { s in s.werte = zip(s.werte, frisch).map { max($1, $0 - 0.06) } }
    }
}

extension Mithoeren {
    /// Ein Mikrofon im Raum liefert viel weniger als der Ton selbst. Die Grenze hält Grundrauschen klein.
    nonisolated static func verstaerkung(spitze: Float) -> Float {
        min(max(0.7 / max(spitze, 1e-6), 1), 30)
    }
}

/// Echte Balken aus dem Raum.
struct MithoerBalken: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            // Vom Raum kommt ein gleichmäßiger Grundpegel; quadriert heben sich die Schläge ab.
            let werte = Mithoeren.aktuell.werte.map { min($0 * $0 * 1.3, 1) }
            Pegelbalken(werte: werte)
        }
        .onAppear { Mithoeren.aktuell.beginnen() }
        .onDisappear { Mithoeren.aktuell.beenden() }
    }
}
