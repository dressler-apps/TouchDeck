import AppKit
import AVFoundation
import SwiftUI
import TouchDeckKit

/// Globale Einstellung: die Client-ID der eigenen Spotify-App.
@MainActor enum SpotifyWerte {
    static var clientID: String { Wirt.werte("spotify")["clientID"] ?? "" }

    static func setzen(_ id: String) {
        var w = Wirt.werte("spotify")
        w["clientID"] = id
        Wirt.werteSetzen("spotify", w)
    }

    /// Gewählte Reiter einer Kachel; ohne Angabe alle.
    nonisolated static func reiter(_ daten: KachelDaten) -> [String]? {
        daten.werte["reiter"].map { $0.split(separator: "\n").map(String.init) }
    }
}

final class SpotifyErweiterung: TouchDeckPlugin {
    override var kennung: String { "spotify" }
    override var name: String { "Spotify" }
    override var kacheln: [KachelArt] {
        [KachelArt(typ: "spotify", name: "Spotify (Player und Bibliothek)", breite: 18, hoehe: 11, wischbar: false)]
    }
    override var tasten: [TastenArt] { [TastenArt(typ: "spotify", name: "Spotify", symbol: "music.note")] }

    override func eingeschaltet(_ an: Bool) { an ? Spotify.aktuell.starten() : Spotify.aktuell.stoppen() }
    override func appStart() { Spotify.aktuell.beimStartAusblenden() }

    // MARK: Kachel

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(SpotifyKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(SpotifyKachelEinstellungen(daten: daten))
    }

    // MARK: Einstellungen

    override var einstellungenSymbol: String? { "music.note" }
    override var status: String { SpotifyWeb.aktuell.angemeldet ? "angemeldet" : "Tasten" }
    override func einstellungen() -> AnyView { AnyView(SpotifyVerbindung()) }

    // MARK: Tasten

    private func aktion(_ daten: TasteDaten) -> SpotifyAktion? { daten.ziel.flatMap(SpotifyAktion.init) }

    override func tasteNeu(_ typ: String) -> TasteDaten { TasteDaten(ziel: SpotifyAktion.playpause.rawValue) }

    override func tasteBild(_ typ: String, _ daten: TasteDaten) -> TasteBild {
        let sp = Spotify.aktuell, gruen = Color(hex: 0x1ED760)
        func bild(_ symbol: String, _ farbe: Color = Color(hex: 0x1ED760)) -> TasteBild {
            TasteBild(symbol: symbol, farbe: farbe, titel: daten.titel)
        }
        switch aktion(daten) {
        case .cover:
            if let cover = sp.cover { return TasteBild(symbol: "music.note", farbe: gruen, bild: cover, zeilen: [sp.titel, sp.interpret]) }
            return TasteBild(symbol: "music.note", farbe: gruen, titel: sp.fehler ?? (sp.laeuft ? sp.titel : "nicht gestartet"),
                             bild: NSWorkspace.shared.icon(forFile: "/Applications/Spotify.app"))
        case .zurueck: return bild("backward.fill")
        case .playpause: return bild(sp.spielt ? "pause.fill" : "play.fill")
        case .vor: return bild("forward.fill")
        case .stumm, .leiser, .lauter:
            let wert = sp.lautstaerke
            return TasteBild(symbol: sp.stumm || wert == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", farbe: Theme.gruen,
                             titel: daten.titel ?? "Spotify", wert: wert.map { "\($0) %" } ?? "–")
        case .playlist: return bild("music.note.list")
        case nil: return bild("questionmark", Theme.gedimmt)
        }
    }

    override func tasteAusfuehren(_ typ: String, _ daten: TasteDaten) async -> Bool {
        if let a = aktion(daten) { Spotify.aktuell.ausfuehren(a, playlist: daten.werte["playlist"]) }
        return true
    }

    override func tasteRegler(_ typ: String, _ daten: TasteDaten) -> TastenRegler? {
        switch aktion(daten) {
        case .stumm, .leiser, .lauter: Spotify.aktuell.regler
        default: nil
        }
    }

    override func tasteEinstellungen(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView {
        AnyView(SpotifyTasteEinstellungen(daten: daten))
    }

    override func tasteKurz(_ typ: String, _ daten: TasteDaten) -> String { "Spotify: \(aktion(daten)?.name ?? "?")" }

    // MARK: Freigaben

    override var eigeneFreigaben: [PluginFreigabe] {
        [PluginFreigabe(kennung: "spotify", name: "Spotify steuern (Automation)", wozu: "Play, Pause, Lautstärke und laufender Titel",
                        liste: "Privacy_Automation", stand: { Self.automation(fragen: false) },
                        erlauben: {
                            // Blockiert, bis die Frage beantwortet ist.
                            await Task.detached { Self.automation(fragen: true).0 }.value != .fehlt
                        }),
         PluginFreigabe(kennung: "ton", name: "Systemaudio",
                        wozu: "Spektrum der Musik; nur der Ton von Spotify wird gelesen, nichts gespeichert",
                        liste: "Privacy_AudioCapture", pruefen: true,
                        stand: {
                            guard let da = UserDefaults.standard.object(forKey: Tonspektrum.freigabeSchluessel) as? Bool else {
                                return (.unbekannt, "„Prüfen“ spielt kurz einen sehr leisen Ton.")
                            }
                            return da ? (.erteilt, "") : (.fehlt, "„Prüfen“ spielt kurz einen sehr leisen Ton.")
                        },
                        erlauben: {
                            let probe = await Tonspektrum.probe()
                            UserDefaults.standard.set(probe.gehoert, forKey: Tonspektrum.freigabeSchluessel)
                            return probe.gehoert
                        }),
         PluginFreigabe(kennung: "mikrofon", name: "Mikrofon",
                        wozu: "Pegel für Musik aus anderen Geräten im Raum; nichts wird gespeichert",
                        liste: "Privacy_Microphone", gebraucht: { UserDefaults.standard.bool(forKey: Mithoeren.anSchluessel) },
                        stand: {
                            let s = AVCaptureDevice.authorizationStatus(for: .audio)
                            return (s == .authorized ? .erteilt : s == .notDetermined ? .offen : .fehlt, "")
                        },
                        erlauben: {
                            guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return false }
                            _ = await AVCaptureDevice.requestAccess(for: .audio)
                            return true
                        })]
    }

    private nonisolated static func automation(fragen: Bool) -> (FreigabeStand, String) {
        let ziel = NSAppleEventDescriptor(bundleIdentifier: Spotify.kennung)
        guard let zeiger = ziel.aeDesc else { return (.unbekannt, "") }
        return switch AEDeterminePermissionToAutomateTarget(zeiger, typeWildCard, typeWildCard, fragen) {
        case noErr: (.erteilt, "")
        case -1743: (.fehlt, "")
        case -1744: (.offen, "")
        default: (.unbekannt, "Spotify zuerst öffnen, dann „Erlauben“.")
        }
    }
}

private struct SpotifyKachelEinstellungen: View {
    @Binding var daten: KachelDaten

    var body: some View {
        Section("Bibliothek zeigt") {
            ForEach(SpotifyKachel.Reiter.allCases, id: \.self) { r in
                Toggle(r.name, isOn: Binding {
                    SpotifyKachel.Reiter.gezeigt(SpotifyWerte.reiter(daten)).contains(r)
                } set: { an in
                    let jetzt = SpotifyKachel.Reiter.gezeigt(SpotifyWerte.reiter(daten))
                    let neu = SpotifyKachel.Reiter.wahl(SpotifyKachel.Reiter.allCases.filter { $0 == r ? an : jetzt.contains($0) })
                    daten.werte["reiter"] = neu.joined(separator: "\n")
                })
            }
            Text("Alles aus: nur der Player, ohne Anmeldung.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Verhalten") {
            Text("Player: Antippen wie die Spotify-Tasten, halten und ziehen regelt die Lautstärke. Liste: Antippen öffnet oder spielt, halten spielt die Liste sofort oder reiht den Titel ein.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct SpotifyTasteEinstellungen: View {
    @Binding var daten: TasteDaten

    var body: some View {
        Picker("Aktion", selection: Binding { daten.ziel ?? "" } set: { daten.ziel = $0 }) {
            ForEach(SpotifyAktion.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
        }
        if daten.ziel == SpotifyAktion.playlist.rawValue {
            Uebernahmefeld(titel: "Playlist-Link", hinweis: "Teilen → Link kopieren", wert: daten.werte["playlist"] ?? "") { text in
                guard let uri = Spotify.uri(text) else { return Wirt.melden("Das ist kein Link zu Spotify.") }
                daten.werte["playlist"] = uri
            }
        }
    }
}

@_cdecl("touchDeckSchnittstelle_SpotifyPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_SpotifyPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(SpotifyErweiterung()).toOpaque()
}
