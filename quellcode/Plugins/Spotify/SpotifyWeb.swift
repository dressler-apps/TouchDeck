import TouchDeckKit
import AppKit
import CryptoKit
import Network
import Observation

/// Playlists, Alben, Künstler, Suche und Warteschlange über die Web API von Spotify. Anmeldung mit der eigenen
/// Client-ID (PKCE, ohne Geheimnis). Abgespielt wird über die Spotify-App auf dem Mac (`Spotify`).
@MainActor @Observable
final class SpotifyWeb {
    static let aktuell = SpotifyWeb()

    struct Eintrag: Identifiable, Equatable, Sendable, Codable {
        var uri: String
        var name: String
        var unter = ""
        /// Adresse eines kleinen Titelbilds.
        var bild: String?
        /// Wann zuletzt gehört (Sekunden seit 1970); nur im Verlauf.
        var zeit: Double?
        /// Länge eines Titels in Sekunden.
        var dauer: Double?
        /// Erscheinungsdatum, Jahr oder ganzer Tag.
        var datum: String?
        /// Erster Interpret, für den Weg vom Album zum Künstler.
        var kuenstlerURI: String?
        var jahr: String { String((datum ?? "").prefix(4)) }
        var id: String { uri }
        var art: String { uri.split(separator: ":").dropFirst().first.map(String.init) ?? "" }
        var kennung: String { uri.split(separator: ":").last.map(String.init) ?? "" }
    }

    /// Ein Ziel der Wiedergabe, wie unter „Connect“ in Spotify.
    struct Geraet: Equatable, Sendable {
        var id: String
        var name: String
        var art: String
        var aktiv: Bool

        /// Antwort von `me/player/devices`; gesperrte Geräte lassen sich nicht ansteuern. Das aktive zuerst.
        static func lesen(_ antwort: Any?) -> [Geraet] {
            let liste = (antwort as? [String: Any])?["devices"] as? [[String: Any]] ?? []
            return liste.compactMap { g -> Geraet? in
                guard let id = g["id"] as? String, let name = g["name"] as? String,
                      g["is_restricted"] as? Bool != true else { return nil }
                return Geraet(id: id, name: name, art: g["type"] as? String ?? "", aktiv: g["is_active"] as? Bool == true)
            }
            .sorted { $0.aktiv != $1.aktiv ? $0.aktiv : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        var zeichen: String {
            switch art {
            case "Computer": "laptopcomputer"
            case "Smartphone": "iphone"
            case "Tablet": "ipad"
            case "TV": "tv"
            default: "hifispeaker.fill"
            }
        }
    }

    static let port: UInt16 = 43821
    static let rueckweg = "http://127.0.0.1:43821/callback"
    static let rechte = "playlist-read-private playlist-read-collaborative user-library-read user-follow-read "
        + "user-read-playback-state user-read-currently-playing user-modify-playback-state user-read-recently-played "
        + "playlist-modify-private"
    static let datei = URL.applicationSupportDirectory.appending(path: "TouchDeck/spotify-token")

    private(set) var angemeldet = Geheimdatei.lesen(SpotifyWeb.datei) != nil
    var meldung = ""
    /// Titel der eigenen Warteschlange (`Warteschlange.swift`).
    var eigene: [Eintrag] = []
    @ObservationIgnored private var zugriff: (token: String, bis: Date)?
    @ObservationIgnored private var horcher: NWListener?
    /// Läuft gerade eine Erneuerung, warten alle auf dieselbe: Ein zweites Einlösen desselben Tokens meldet ab.
    @ObservationIgnored private var erneuerung: Task<Void, Never>?
    /// Spotify hat gebremst; bis dahin wird nicht gefragt.
    @ObservationIgnored private var gesperrtBis = Date.distantPast
    /// Je Album die zuletzt gehörten Titel, während TouchDeck läuft.
    @ObservationIgnored private var gehoerteTitel: [String: Set<String>] = [:]

    // MARK: Anmeldung

    nonisolated static func base64url(_ daten: Data) -> String {
        daten.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func challenge(_ verifier: String) -> String {
        base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private nonisolated static func zufall() -> String {
        base64url(Data((0..<48).map { _ in UInt8.random(in: .min ... .max) }))
    }

    /// Öffnet die Anmeldeseite von Spotify und wartet lokal auf die Antwort.
    func anmelden(clientID: String) {
        guard !clientID.isEmpty else { meldung = "Client-ID fehlt"; return }
        horcher?.cancel()
        let verifier = Self.zufall(), zustand = Self.zufall()
        let einstellungen = NWParameters.tcp
        // Nur für diesen Mac erreichbar.
        einstellungen.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        einstellungen.allowLocalEndpointReuse = true
        guard let neu = try? NWListener(using: einstellungen) else { meldung = "Port \(Self.port) ist belegt"; return }
        horcher = neu
        neu.newConnectionHandler = { [weak self] verbindung in
            verbindung.start(queue: .main)
            verbindung.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { daten, _, _, _ in
                let anfrage = String(decoding: daten ?? Data(), as: UTF8.self)
                let seite = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n"
                    + "<p style=\"font:18px sans-serif\">Fertig. Du kannst dieses Fenster schließen und zu TouchDeck zurückkehren.</p>"
                verbindung.send(content: Data(seite.utf8), completion: .contentProcessed { _ in verbindung.cancel() })
                MainActor.assumeIsolated {
                    guard let self, let antwort = Self.antwort(anfrage), antwort.zustand == zustand else { return }
                    self.horcher?.cancel()
                    self.horcher = nil
                    guard let code = antwort.code else { self.meldung = "Anmeldung abgelehnt"; return }
                    Task {
                        await self.token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.rueckweg,
                                          "client_id": clientID, "code_verifier": verifier])
                    }
                }
            }
        }
        neu.start(queue: .main)
        var adresse = URLComponents(string: "https://accounts.spotify.com/authorize")!
        adresse.queryItems = ["response_type": "code", "client_id": clientID, "scope": Self.rechte, "redirect_uri": Self.rueckweg,
                              "state": zustand, "code_challenge_method": "S256", "code_challenge": Self.challenge(verifier)]
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        meldung = "im Browser anmelden …"
        NSWorkspace.shared.open(adresse.url!)
    }

    /// Code und Zustand aus der Anfragezeile des Browsers.
    nonisolated static func antwort(_ anfrage: String) -> (code: String?, zustand: String)? {
        let teile = anfrage.prefix { $0 != "\r" }.split(separator: " ")
        guard teile.count > 1, let url = URLComponents(string: "http://127.0.0.1" + teile[1]), url.path == "/callback",
              let zustand = url.queryItems?.first(where: { $0.name == "state" })?.value else { return nil }
        return (url.queryItems?.first { $0.name == "code" }?.value, zustand)
    }

    func abmelden() {
        horcher?.cancel()
        _ = Geheimdatei.speichern("", in: Self.datei)
        (zugriff, angemeldet, meldung) = (nil, false, "")
    }

    private func token(_ felder: [String: String]) async {
        var anfrage = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 15)
        anfrage.httpMethod = "POST"
        anfrage.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var erlaubt = CharacterSet.alphanumerics
        erlaubt.insert(charactersIn: "-._~")
        anfrage.httpBody = Data(felder.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: erlaubt) ?? "")" }
            .joined(separator: "&").utf8)
        guard let (daten, antwort) = try? await URLSession.shared.data(for: anfrage),
              let w = (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any] else { meldung = "Spotify nicht erreichbar"; return }
        guard (antwort as? HTTPURLResponse)?.statusCode == 200, let neu = w["access_token"] as? String else {
            meldung = "Anmeldung fehlgeschlagen: \(w["error_description"] as? String ?? w["error"] as? String ?? "unbekannt")"
            if w["error"] as? String == "invalid_grant" { abmeldenBehaltenMeldung() }
            return
        }
        zugriff = (neu, Date() + ((w["expires_in"] as? NSNumber)?.doubleValue ?? 3600) - 60)
        if let dauer = w["refresh_token"] as? String { _ = Geheimdatei.speichern(dauer, in: Self.datei) }
        (angemeldet, meldung) = (true, "")
    }

    private func abmeldenBehaltenMeldung() {
        let m = meldung
        abmelden()
        meldung = m
    }

    // MARK: Abfragen

    /// Listen, die sich selten ändern, werden eine Weile aufgehoben: Zurückblättern kostet dann keine Anfrage.
    @ObservationIgnored private var aufgehoben: [String: (bis: Date, antwort: Any)] = [:]

    func vergessen() { aufgehoben = [:] }

    private static let basis = "https://api.spotify.com/v1/"

    func anfragen(_ methode: String, _ pfad: String, _ parameter: [String: String], koerper: [String: Any]? = nil,
                          merken: TimeInterval = 0, clientID: String) async -> Any? {
        let schluessel = pfad + "?" + parameter.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: "&")
        if merken > 0, let alt = aufgehoben[schluessel], alt.bis > Date() { return alt.antwort }
        guard Date() >= gesperrtBis else {
            meldung = "Spotify bremst bis " + gesperrtBis.formatted(date: .omitted, time: .shortened) + " Uhr"
            return nil
        }
        if (zugriff?.bis ?? .distantPast) < Date() {
            if erneuerung == nil {
                guard let dauer = Geheimdatei.lesen(Self.datei) else { angemeldet = false; return nil }
                erneuerung = Task {
                    await token(["grant_type": "refresh_token", "refresh_token": dauer, "client_id": clientID])
                    erneuerung = nil
                }
            }
            await erneuerung?.value
        }
        guard let zugriff else { return nil }
        var teile = URLComponents(string: Self.basis + pfad)!
        if !parameter.isEmpty { teile.queryItems = parameter.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var anfrage = URLRequest(url: teile.url!, timeoutInterval: 15)
        anfrage.httpMethod = methode
        anfrage.setValue("Bearer " + zugriff.token, forHTTPHeaderField: "Authorization")
        if let koerper {
            anfrage.httpBody = try? JSONSerialization.data(withJSONObject: koerper)
            anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (daten, antwort) = try? await URLSession.shared.data(for: anfrage),
              let status = (antwort as? HTTPURLResponse)?.statusCode else { meldung = "Spotify nicht erreichbar"; return nil }
        guard (200..<300).contains(status) else {
            meldung = switch status {
            case 401: "Anmeldung abgelaufen"
            case 403: "Spotify erlaubt das nicht (Premium? Nutzer in der App eingetragen?)"
            case 404: "Nicht gefunden oder kein Gerät spielt"
            case 429: "Zu viele Anfragen, kurz warten"
            default: "Spotify meldet Fehler \(status)"
            }
            if status == 401 { self.zugriff = nil }
            if status == 429 {
                let warten = (antwort as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 30
                gesperrtBis = Date() + max(warten, 5)
            }
            return nil
        }
        meldung = ""
        let w = (try? JSONSerialization.jsonObject(with: daten)) ?? [String: Any]()
        if merken > 0 { aufgehoben[schluessel] = (Date() + merken, w) }
        return w
    }

    /// Ein Eintrag aus einer Antwort; manche Listen verpacken ihn in „album“, „item“ oder „track“.
    nonisolated static func eintrag(_ roh: Any) -> Eintrag? {
        guard var w = roh as? [String: Any] else { return nil }
        if w["uri"] == nil, let innen = (w["item"] ?? w["track"] ?? w["album"]) as? [String: Any] { w = innen }
        guard let uri = w["uri"] as? String, let name = w["name"] as? String else { return nil }
        let namen = (w["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
        // Die Bilder kommen vom größten zum kleinsten; das kleinste ab 100 Punkten reicht.
        let bilder = (w["images"] ?? (w["album"] as? [String: Any])?["images"]) as? [[String: Any]] ?? []
        let bild = bilder.last { (($0["width"] as? NSNumber)?.intValue ?? 0) >= 100 } ?? bilder.first
        return Eintrag(uri: uri, name: name, unter: namen ?? (w["owner"] as? [String: Any])?["display_name"] as? String ?? "",
                       bild: bild?["url"] as? String, dauer: (w["duration_ms"] as? NSNumber).map { $0.doubleValue / 1000 },
                       datum: (w["release_date"] ?? (w["album"] as? [String: Any])?["release_date"]) as? String,
                       kuenstlerURI: (w["artists"] as? [[String: Any]])?.first?["uri"] as? String)
    }

    nonisolated static func eintraege(_ liste: Any?) -> [Eintrag] {
        (liste as? [Any] ?? []).compactMap(eintrag)
    }

    /// Lange Listen kommen seitenweise; nach vier Seiten ist Schluss.
    func seite(_ pfad: String, _ parameter: [String: String], _ clientID: String, merken: TimeInterval = 0) async -> [Eintrag]? {
        var (pfad, parameter) = (pfad, parameter)
        var alle: [Eintrag] = []
        for nummer in 0..<4 {
            guard let w = await anfragen("GET", pfad, parameter, merken: merken, clientID: clientID) as? [String: Any] else {
                return nummer == 0 ? nil : alle
            }
            // Gefolgte Künstler stecken eine Ebene tiefer.
            let inhalt = w["artists"] as? [String: Any] ?? w
            alle += Self.eintraege(inhalt["items"] ?? w["queue"])
            guard let weiter = inhalt["next"] as? String, weiter.hasPrefix(Self.basis) else { break }
            (pfad, parameter) = (String(weiter.dropFirst(Self.basis.count)), [:])
        }
        return alle
    }

    func playlists(_ id: String) async -> [Eintrag]? { await seite("me/playlists", ["limit": "50"], id, merken: 600) }
    func alben(_ id: String) async -> [Eintrag]? { await seite("me/albums", ["limit": "50"], id, merken: 600) }
    func kuenstler(_ id: String) async -> [Eintrag]? {
        await seite("me/following", ["type": "artist", "limit": "50"], id, merken: 600)
    }
    func warteschlange(_ id: String) async -> [Eintrag]? { await seite("me/player/queue", [:], id) }

    /// Titel einer Playlist oder eines Albums.
    func inhalt(_ e: Eintrag, _ id: String) async -> [Eintrag]? {
        e.art == "album" ? await seite("albums/\(e.kennung)/tracks", ["limit": "50"], id, merken: 3600)
            : await seite("playlists/\(e.kennung)/items", ["limit": "50"], id, merken: 600)
    }

    /// Veröffentlichungen eines Künstlers einer Art (`album`, `single`, `compilation`), das Neueste zuerst.
    func werke(_ e: Eintrag, _ art: String, _ id: String) async -> [Eintrag]? {
        await seite("artists/\(e.kennung)/albums", ["include_groups": art, "limit": "10"], id, merken: 3600)?
            .sorted { ($0.datum ?? "") > ($1.datum ?? "") }
    }

    /// Bild und Name eines Künstlers; der Verlauf kennt nur den Namen.
    func kuenstler(uri: String, _ id: String) async -> Eintrag? {
        let kennung = uri.split(separator: ":").last.map(String.init) ?? ""
        return await anfragen("GET", "artists/\(kennung)", [:], merken: 3600, clientID: id).flatMap(Self.eintrag)
    }

    // MARK: Zuletzt gehört

    /// Spotify nennt nur die letzten 50 Titel; was einmal dabei war, merkt sich TouchDeck.
    struct Verlauf: Equatable, Codable {
        var alben: [Eintrag] = []
        var kuenstler: [Eintrag] = []
        var playlists: [String] = []
        var playlistZeiten: [String: Double]?

        /// Ab so vielen verschiedenen Titeln gilt ein Album als gehört, auch ohne als Album gestartet zu sein.
        static let titelJeAlbum = 3

        /// Antwort von `me/player/recently-played`. Ein Album zählt, wenn es selbst lief oder mehrere Titel daraus.
        static func lesen(_ antwort: Any?) -> Verlauf {
            let posten = (antwort as? [String: Any])?["items"] as? [[String: Any]] ?? []
            var v = Verlauf(), alben: [Eintrag] = [], titelJe: [String: Set<String>] = [:], gestartet = Set<String>()
            for e in posten {
                let titel = e["track"] as? [String: Any]
                let zeit = (e["played_at"] as? String).flatMap(zeitpunkt)
                let kontext = (e["context"] as? [String: Any])
                let uri = kontext?["uri"] as? String
                if var album = titel?["album"].flatMap(SpotifyWeb.eintrag) {
                    album.zeit = zeit
                    alben.append(album)
                    titelJe[album.uri, default: []].insert(titel?["uri"] as? String ?? titel?["name"] as? String ?? "")
                    if uri == album.uri { gestartet.insert(album.uri) }
                }
                v.kuenstler += SpotifyWeb.eintraege(titel?["artists"]).map { k in
                    var k = k
                    k.zeit = zeit
                    return k
                }
                if kontext?["type"] as? String == "playlist", let uri {
                    v.playlists.append(uri)
                    if let zeit { v.playlistZeiten = (v.playlistZeiten ?? [:]).merging([uri: zeit], uniquingKeysWith: max) }
                }
            }
            v.alben = alben.filter { gestartet.contains($0.uri) || (titelJe[$0.uri]?.count ?? 0) >= titelJeAlbum }
            return Verlauf().dazu(v)
        }

        private static func zeitpunkt(_ text: String) -> Double? {
            let mitBruchteil = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            return ((try? mitBruchteil.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)))?.timeIntervalSince1970
        }

        /// Beides zusammen, je Eintrag mit der neuesten Zeit, das zuletzt Gehörte vorn, höchstens 40 je Liste.
        func dazu(_ neu: Verlauf) -> Verlauf {
            func ordnen<T>(_ liste: [T], _ schluessel: (T) -> String, _ zeit: (T) -> Double) -> [T] {
                var beste: [String: (T, Double, Int)] = [:]
                for (platz, e) in liste.enumerated() {
                    let k = schluessel(e)
                    if let alt = beste[k] {
                        if zeit(e) > alt.1 { beste[k] = (e, zeit(e), alt.2) }
                    } else {
                        beste[k] = (e, zeit(e), platz)
                    }
                }
                return beste.values.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.prefix(40).map(\.0)
            }
            let zeiten = (playlistZeiten ?? [:]).merging(neu.playlistZeiten ?? [:], uniquingKeysWith: max)
            let listen = ordnen(neu.playlists + playlists, { $0 }, { zeiten[$0] ?? 0 })
            return Verlauf(alben: ordnen(neu.alben + alben, \.uri, { $0.zeit ?? 0 }),
                           kuenstler: ordnen(neu.kuenstler + kuenstler, \.uri, { $0.zeit ?? 0 }),
                           playlists: listen, playlistZeiten: zeiten.filter { listen.contains($0.key) })
        }

        /// Alben ohne Zeit stammen aus der Zeit, als jeder einzelne Titel sein Album mitbrachte.
        var bereinigt: Verlauf {
            var v = self
            v.alben.removeAll { $0.zeit == nil }
            return v
        }
    }

    private static let verlaufSchluessel = "spotifyVerlauf"

    private(set) var verlauf = UserDefaults.standard.data(forKey: SpotifyWeb.verlaufSchluessel)
        .flatMap { try? JSONDecoder().decode(Verlauf.self, from: $0) }?.bereinigt ?? Verlauf()
    /// Ohne das Recht dafür bleibt die Anmeldung gültig, nur „Zuletzt“ fehlt.
    private(set) var verlaufGesperrt = false

    func merken(_ neu: Verlauf) {
        let zusammen = verlauf.dazu(neu)
        guard zusammen != verlauf else { return }
        verlauf = zusammen
        UserDefaults.standard.set(try? JSONEncoder().encode(verlauf), forKey: Self.verlaufSchluessel)
    }

    func verlaufLesen(_ id: String) async {
        let antwort = await anfragen("GET", "me/player/recently-played", ["limit": "50"], clientID: id)
        verlaufGesperrt = antwort == nil && meldung.hasPrefix("Spotify erlaubt das nicht")
        if verlaufGesperrt { meldung = "" }
        if let antwort { merken(Verlauf.lesen(antwort)) }
    }

    /// Eben selbst gestartet.
    func gestartet(_ e: Eintrag) {
        var e = e
        e.zeit = Date().timeIntervalSince1970
        switch e.art {
        case "album": merken(Verlauf(alben: [e]))
        case "artist": merken(Verlauf(kuenstler: [e]))
        case "playlist": merken(Verlauf(playlists: [e.uri], playlistZeiten: [e.uri: e.zeit ?? 0]))
        default: break
        }
    }

    /// Die laufende Wiedergabe mitschreiben, auch die auf anderen Geräten.
    func gehoert(_ lauf: Wiedergabe) {
        guard lauf.spielt, var album = lauf.albumEintrag else { return }
        var titel = gehoerteTitel[album.uri] ?? []
        guard titel.insert(lauf.titel).inserted else { return }
        gehoerteTitel[album.uri] = titel
        guard lauf.kontext == album.uri || titel.count >= Verlauf.titelJeAlbum else { return }
        album.zeit = Date().timeIntervalSince1970
        merken(Verlauf(alben: [album]))
    }

    /// Zuletzt Gehörtes zuerst, auch nicht Gespeichertes; danach alles Übrige aus der Bibliothek.
    nonisolated static func zuerst(_ gehoert: [Eintrag], _ bibliothek: [Eintrag]) -> [Eintrag] {
        // Der Verlauf kennt Künstler ohne Bild; die Bibliothek hat eines.
        let bekannt = Dictionary(bibliothek.map { ($0.uri, $0) }, uniquingKeysWith: { a, _ in a })
        let vorn = Set(gehoert.map(\.uri))
        return gehoert.map { bekannt[$0.uri] ?? $0 } + bibliothek.filter { !vorn.contains($0.uri) }
    }

    /// Zuletzt Gehörtes zuerst, der Rest in der Reihenfolge von Spotify.
    nonisolated static func sortiert(_ liste: [Eintrag], nach uris: [String]) -> [Eintrag] {
        let platz = Dictionary(uris.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return liste.enumerated().sorted { (platz[$0.element.uri] ?? .max, $0.offset) < (platz[$1.element.uri] ?? .max, $1.offset) }
            .map(\.element)
    }

    func wiedergabe(_ id: String) async -> Wiedergabe? {
        Wiedergabe.lesen(await anfragen("GET", "me/player", [:], clientID: id))
    }

    /// `nil`: Die Abfrage ging schief, der Grund steht in `meldung`.
    func geraete(_ id: String) async -> [Geraet]? {
        await anfragen("GET", "me/player/devices", [:], clientID: id).map(Geraet.lesen)
    }

    /// Wiedergabe auf ein anderes Gerät legen; ob sie läuft oder angehalten ist, bleibt.
    func uebertragen(auf geraet: Geraet, _ id: String) async -> Bool {
        guard !Sperre.aktiv else { return false }
        return await anfragen("PUT", "me/player", [:], koerper: ["device_ids": [geraet.id]], clientID: id) != nil
    }

    /// Lautstärke des Geräts, das gerade spielt.
    func lautstaerke(_ wert: Int, _ id: String) async -> Bool {
        await anfragen("PUT", "me/player/volume", ["volume_percent": String(wert)], clientID: id) != nil
    }

    /// `arten` wie bei Spotify, z. B. „album“; je Art höchstens 10 Treffer, weitere über `ab`.
    func suchen(_ text: String, arten: String = "artist,album,track,playlist", ab: Int = 0, _ id: String) async -> [Eintrag]? {
        guard let w = await anfragen("GET", "search", ["q": text, "type": arten, "limit": "10", "offset": String(ab)],
                                     merken: 3600, clientID: id) as? [String: Any] else { return nil }
        return ["artists", "albums", "tracks", "playlists"].flatMap { Self.eintraege((w[$0] as? [String: Any])?["items"]) }
    }

    func einreihen(_ e: Eintrag, _ id: String) async {
        guard !Sperre.aktiv else { return }
        if await anfragen("POST", "me/player/queue", ["uri": e.uri], clientID: id) != nil { meldung = "„\(e.name)“ eingereiht" }
    }
}
