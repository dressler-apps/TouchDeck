import AppKit
import Network
import Observation
import TouchDeckKit

/// Hält das Mischpult verbunden und gibt den Plugins ihren Takt.
@MainActor @Observable
final class Verbindungen {
    let sq = SQ()

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private var timer: Timer?

    init(store: ConfigStore) {
        self.store = store
    }

    @ObservationIgnored private var wach: NSObjectProtocol?
    @ObservationIgnored private let netzwache = NWPathMonitor()
    @ObservationIgnored private var netzDa = true

    /// Gegen App-Nap und nach Unterbrechungen: die Verbindungen sollen von selbst wiederkommen.
    private func verbindungenHalten() {
        // Gedrosselt käme das Lebenszeichen ans Pult zu spät, es trennt nach rund 6 s.
        wach = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                     reason: "Verbindungen zu Geräten halten")
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                self?.neuVerbinden()
            }
        }
        netzwache.pathUpdateHandler = { [weak self] pfad in
            let da = pfad.status == .satisfied
            Task { @MainActor in
                guard let self, da != self.netzDa else { return }
                self.netzDa = da
                if da { self.neuVerbinden() }
            }
        }
        netzwache.start(queue: .global(qos: .utility))
    }

    private func neuVerbinden() {
        for p in Plugins.geladen.values { p.neuVerbinden() }
        sq.neuVerbinden()
    }

    func starten() {
        verbindungenHalten()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pluginTakt()
                self?.sqPruefen()
            }
        }
        timer?.tolerance = 0.1
    }

    private func pluginTakt() {
        Plugins.takt(Set(store.config.moeglicheKacheln.filter { store.config.angebot($0.typ) }.map(\.typ.rawValue)))
    }

    private func sqPruefen() {
        sq.pruefen(store.config.aktiv(.sq) ? store.config.sqAdresse : "")
    }
}
