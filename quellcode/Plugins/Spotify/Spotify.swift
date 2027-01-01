import TouchDeckKit
import AppKit
import Observation

/// Steuerung der Spotify-App auf dem Mac per AppleScript, ohne Anmeldung bei Spotify.
enum SpotifyAktion: String, CaseIterable, Sendable {
    case cover, zurueck, playpause, vor, stumm, leiser, lauter, playlist

    var name: String {
        switch self {
        case .cover: "Cover und Titel"
        case .zurueck: "Zurück"
        case .playpause: "Play/Pause"
        case .vor: "Vor"
        case .stumm: "Stumm"
        case .leiser: "Leiser"
        case .lauter: "Lauter"
        case .playlist: "Playlist starten"
        }
    }
}

@MainActor @Observable
final class Spotify {
    static let aktuell = Spotify()

    var regler: TastenRegler {
        TastenRegler(name: "Spotify", wert: lautstaerke.map { Double($0) / 100 }, farbe: Theme.gruen) { [weak self] wert in
            self?.lautstaerkeSetzen(Int((wert * 100).rounded()))
        }
    }

    private(set) var laeuft = false
    private(set) var spielt = false
    private(set) var stumm = false
    /// 0…100; `nil`, solange Spotify nicht läuft.
    private(set) var lautstaerke: Int?
    @ObservationIgnored private var sendet = false
    private(set) var titel = ""
    private(set) var interpret = ""
    private(set) var cover: NSImage?
    /// Grund, warum die Steuerung nicht geht.
    private(set) var fehler: String?

    nonisolated static let kennung = "com.spotify.client"
    @ObservationIgnored private var coverAdresse = ""
    @ObservationIgnored private var lautstaerkeVorStumm = 50
    @ObservationIgnored private var takt: Timer?
    @ObservationIgnored private var liest = false
    @ObservationIgnored private var meldungen: NSObjectProtocol?

    /// Ab jetzt den Stand verfolgen. Spotify meldet Änderungen selbst; der Takt fängt nur Verpasstes auf.
    func starten() {
        guard takt == nil else { return }
        meldungen = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lesen() }
        }
        takt = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lesen() }
        }
        lesen()
    }

    /// Modul ausgeschaltet: nichts mehr abfragen.
    func stoppen() {
        takt?.invalidate()
        takt = nil
        meldungen.map(DistributedNotificationCenter.default().removeObserver)
        meldungen = nil
        leeren()
    }

    private var gestartet: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.kennung).isEmpty
    }

    func lesen() {
        // „tell application“ würde Spotify sonst starten.
        guard gestartet else { return leeren() }
        // Solange macOS nach der Erlaubnis fragt, keine weiteren Abfragen stapeln.
        guard !liest else { return }
        liest = true
        Task {
            let antwort = await Self.skript(Self.abfrage)
            liest = false
            uebernehmen(antwort)
        }
    }

    private func leeren() {
        laeuft = false
        spielt = false
        titel = ""
        interpret = ""
        cover = nil
        coverAdresse = ""
        lautstaerke = nil
    }

    private func uebernehmen(_ antwort: Antwort) {
        guard case let .text(text) = antwort else {
            if case let .fehler(meldung) = antwort { fehler = meldung }
            return
        }
        guard let stand = Self.stand(text) else { return }
        fehler = nil
        laeuft = true
        spielt = stand.spielt
        stumm = stand.lautstaerke == 0
        if !sendet { lautstaerke = stand.lautstaerke }
        titel = stand.titel
        interpret = stand.interpret
        coverLaden(stand.cover)
    }

    private func coverLaden(_ adresse: String) {
        guard adresse != coverAdresse else { return }
        coverAdresse = adresse
        cover = nil
        guard let url = URL(string: adresse), url.scheme == "https" else { return }
        Task {
            guard let (daten, _) = try? await URLSession.shared.data(from: url), adresse == coverAdresse else { return }
            cover = NSImage(data: daten)
        }
    }

    /// Beim Ziehen: immer nur ein Befehl unterwegs, danach gleich der neueste Wert.
    func lautstaerkeSetzen(_ wert: Int) {
        guard !Sperre.aktiv else { return }
        guard gestartet else { return }
        lautstaerke = min(max(wert, 0), 100)
        stumm = lautstaerke == 0
        guard !sendet else { return }
        sendet = true
        Task {
            var geschickt = -1
            while let w = lautstaerke, w != geschickt {
                geschickt = w
                let antwort = await Self.skript("tell application id \"\(Self.kennung)\" to set sound volume to \(w)")
                if case let .fehler(meldung) = antwort { fehler = meldung; break }
            }
            sendet = false
        }
    }

    func ausfuehren(_ aktion: SpotifyAktion, playlist: String? = nil) {
        guard !Sperre.aktiv else { return }
        // Nur Play und Playlist dürfen Spotify starten.
        if !gestartet && aktion != .playpause && aktion != .playlist {
            if aktion == .cover { NSWorkspace.shared.open(URL(string: "spotify:")!) }
            return
        }
        let befehl: String
        switch aktion {
        case .cover, .playpause: befehl = "playpause"
        case .zurueck: befehl = "previous track"
        case .vor: befehl = "next track"
        case .lauter: befehl = "set sound volume to (sound volume + 10)"
        case .leiser: befehl = "set sound volume to (sound volume - 10)"
        case .stumm:
            befehl = """
            if sound volume > 0 then
              set alt to sound volume
              set sound volume to 0
              return alt
            else
              set sound volume to \(lautstaerkeVorStumm)
            end if
            """
        case .playlist:
            guard let adresse = playlist.flatMap(Self.uri) else { return }
            befehl = "play track \"\(adresse)\""
        }
        let fenster = aktion == .playlist ? fensterStand() : nil
        Task {
            let antwort = await Self.skript("tell application id \"\(Self.kennung)\"\n\(befehl)\nend tell")
            if case let .fehler(meldung) = antwort { fehler = meldung }
            if let fenster { await imHintergrundHalten(fenster) }
            if aktion == .stumm, case let .text(alt) = antwort, let wert = Int(alt) { lautstaerkeVorStumm = wert }
            // Spotify braucht einen Moment, bis der neue Stand abfragbar ist.
            try? await Task.sleep(for: .milliseconds(400))
            lesen()
        }
    }

    /// Eine URI abspielen, auf Wunsch innerhalb eines Albums oder einer Playlist; darf Spotify starten.
    func abspielen(_ uri: String, in kontext: String? = nil) {
        guard !Sperre.aktiv, let ziel = Self.uri(uri) else { return }
        let umgebung = kontext.flatMap(Self.uri).map { " in context \"\($0)\"" } ?? ""
        let fenster = fensterStand()
        Task {
            let antwort = await Self.skript("tell application id \"\(Self.kennung)\" to play track \"\(ziel)\"\(umgebung)")
            if case let .fehler(meldung) = antwort { fehler = meldung }
            await imHintergrundHalten(fenster)
            try? await Task.sleep(for: .milliseconds(400))
            lesen()
        }
    }

    // MARK: Fenster

    nonisolated static let ausblendenSchluessel = "spotifyAusblenden"
    @ObservationIgnored private var startMeldung: NSObjectProtocol?

    /// Einmal beim Start von TouchDeck: ein offenes Spotify ausblenden. Kurz nach dem Anmelden auch eines,
    /// das erst noch startet. Später selbst geöffnet bleibt es sichtbar.
    func beimStartAusblenden() {
        guard UserDefaults.standard.bool(forKey: Self.ausblendenSchluessel) else { return }
        verbergen()
        guard ProcessInfo.processInfo.systemUptime < 600 else { return }
        startMeldung = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] meldung in
            let app = meldung.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.kennung else { return }
            MainActor.assumeIsolated { self?.verbergen() }
        }
        Task {
            try? await Task.sleep(for: .seconds(300))
            startMeldung.map(NSWorkspace.shared.notificationCenter.removeObserver)
            startMeldung = nil
        }
    }

    /// Das Fenster erscheint oft erst nach dem Start, darum mehrmals.
    private func verbergen() {
        Task {
            for pause in [0, 1, 3, 6] {
                try? await Task.sleep(for: .seconds(pause))
                NSRunningApplication.runningApplications(withBundleIdentifier: Self.kennung).first?.hide()
            }
        }
    }

    private struct Fensterstand {
        var vorn: Bool
        var sichtbar: Bool
    }

    private func fensterStand() -> Fensterstand {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.kennung).first else {
            return Fensterstand(vorn: false, sichtbar: false)
        }
        let fenster = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let sichtbar = fenster.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0
        }
        return Fensterstand(vorn: NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                            sichtbar: sichtbar)
    }

    /// Nur ausblenden, was der Befehl selbst nach vorn oder auf den Schirm geholt hat.
    nonisolated static func ausblenden(warVorn: Bool, warSichtbar: Bool, istVorn: Bool, istSichtbar: Bool) -> Bool {
        (!warVorn && istVorn) || (!warSichtbar && istSichtbar)
    }

    /// Beim Abspielen holt Spotify gern sein Fenster hervor, auch etwas verzögert.
    private func imHintergrundHalten(_ davor: Fensterstand) async {
        for pause in [200, 600, 1200] {
            try? await Task.sleep(for: .milliseconds(pause))
            let jetzt = fensterStand()
            if Self.ausblenden(warVorn: davor.vorn, warSichtbar: davor.sichtbar, istVorn: jetzt.vorn, istSichtbar: jetzt.sichtbar) {
                NSRunningApplication.runningApplications(withBundleIdentifier: Self.kennung).first?.hide()
            }
        }
    }

    // MARK: AppleScript

    nonisolated static let abfrage = """
    tell application id "\(kennung)"
      set z to player state as string
      set v to sound volume
      if z is "stopped" then return z & linefeed & v
      return z & linefeed & v & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & (artwork url of current track)
    end tell
    """

    struct Stand: Equatable {
        var spielt: Bool
        var lautstaerke: Int
        var titel = ""
        var interpret = ""
        var cover = ""
    }

    nonisolated static func stand(_ text: String) -> Stand? {
        let z = text.components(separatedBy: "\n")
        guard z.count >= 2, let laut = Int(z[1]) else { return nil }
        var stand = Stand(spielt: z[0] == "playing", lautstaerke: laut)
        if z.count >= 5 { (stand.titel, stand.interpret, stand.cover) = (z[2], z[3], z[4]) }
        return stand
    }

    /// Nimmt "spotify:playlist:…" oder einen geteilten Link und liefert die Spotify-URI.
    nonisolated static func uri(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: t), url.host == "open.spotify.com" {
            let teile = url.pathComponents.filter { $0 != "/" && !$0.hasPrefix("intl-") }
            guard teile.count >= 2 else { return nil }
            t = "spotify:\(teile[teile.count - 2]):\(teile[teile.count - 1])"
        }
        let muster = /spotify:(playlist|album|artist|track):[A-Za-z0-9]+/
        return t.wholeMatch(of: muster) != nil ? t : nil
    }

    private enum Antwort: Sendable {
        case text(String)
        case fehler(String)
    }

    /// Als eigener Prozess, damit die Oberfläche nicht wartet, etwa während macOS nach der Erlaubnis fragt.
    private nonisolated static func skript(_ quelle: String) async -> Antwort {
        await withCheckedContinuation { fertig in
            let prozess = Process()
            let ausgabe = Pipe(), meldungen = Pipe()
            prozess.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            prozess.arguments = ["-e", quelle]
            prozess.standardOutput = ausgabe
            prozess.standardError = meldungen
            prozess.terminationHandler = { p in
                func lesen(_ rohr: Pipe) -> String {
                    String(decoding: rohr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        .trimmingCharacters(in: .newlines)
                }
                if p.terminationStatus == 0 {
                    fertig.resume(returning: .text(lesen(ausgabe)))
                } else {
                    let grund = lesen(meldungen).contains("-1743") ? "keine Erlaubnis" : "keine Antwort"
                    fertig.resume(returning: .fehler(grund))
                }
            }
            do { try prozess.run() } catch {
                prozess.terminationHandler = nil
                fertig.resume(returning: .fehler("keine Antwort"))
            }
        }
    }
}
