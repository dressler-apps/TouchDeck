import Foundation
import Observation
import Security
import TouchDeckKit

/// Zugriffstoken in einer eigenen Datei, die nur das eigene Benutzerkonto lesen darf; es steht nie in config.json
/// und kommt damit auch nicht in eine Sicherung.
///
/// Nicht im Schlüsselbund: Ohne Team-ID in der Signatur fragt macOS dort nach jeder neuen Version wieder.
enum Zugang {
    static let datei = URL.applicationSupportDirectory.appending(path: "TouchDeck/ha-token")

    static func token() -> String? {
        if !FileManager.default.fileExists(atPath: datei.path) { umziehen() }
        return lesen(datei)
    }

    static func lesen(_ datei: URL) -> String? {
        Geheimdatei.lesen(datei)
    }

    static func speichern(_ token: String, in datei: URL = datei) -> Bool {
        Geheimdatei.speichern(token, in: datei)
    }

    /// Einmalig das Token früherer Versionen aus dem Schlüsselbund holen. Wird das abgelehnt, bleibt die Datei leer,
    /// damit nicht bei jedem Start erneut gefragt wird; das Token lässt sich dann in den Einstellungen eintragen.
    private static func umziehen() {
        let eintrag: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                      kSecAttrService as String: "TouchDeck Home Assistant",
                                      kSecAttrAccount as String: "token"]
        var frage = eintrag
        frage[kSecReturnData as String] = true
        var ergebnis: CFTypeRef?
        let status = SecItemCopyMatching(frage as CFDictionary, &ergebnis)
        let alt = (ergebnis as? Data).map { String(decoding: $0, as: UTF8.self) }
        if speichern(alt ?? ""), status == errSecSuccess { SecItemDelete(eintrag as CFDictionary) }
    }
}

/// Anmeldung mit Benutzer und Passwort über die Schnittstelle von Home Assistant. Behalten wird nur das
/// Erneuerungs-Token; das Passwort geht einmal an Home Assistant und wird nirgends gespeichert.
enum HAAnmeldung {
    /// Steht in der Token-Datei vor einem Erneuerungs-Token; ohne Vorsatz ist es ein langlebiges Token.
    static let vorsatz = "erneuern:"
    static let kennung = "https://dressler-apps.github.io/TouchDeck/"

    enum Schritt: Equatable, Sendable {
        case fertig(String)
        case code(ablauf: String)
        case fehler(String)
    }

    /// POST an einen Pfad; `formular`: als Formular statt JSON. `nil`: keine Verbindung.
    typealias Senden = @Sendable (_ pfad: String, _ felder: [String: String], _ formular: Bool) async -> (Int, Data)?

    static func senden(an adresse: String) -> Senden {
        { pfad, felder, formular in
            guard let ws = HomeAssistant.websocket(adresse),
                  var teile = URLComponents(url: ws, resolvingAgainstBaseURL: false) else { return nil }
            teile.scheme = teile.scheme == "wss" ? "https" : "http"
            teile.path = pfad
            guard let url = teile.url else { return nil }
            var anfrage = URLRequest(url: url, timeoutInterval: 10)
            anfrage.httpMethod = "POST"
            if formular {
                var erlaubt = CharacterSet.alphanumerics
                erlaubt.insert(charactersIn: "-._~")
                let text = felder.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: erlaubt) ?? "")" }
                anfrage.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                anfrage.httpBody = Data(text.joined(separator: "&").utf8)
            } else {
                var inhalt: [String: Any] = felder
                // Home Assistant erwartet den Anmeldeweg als Liste.
                if felder["handler"] != nil { inhalt["handler"] = ["homeassistant", NSNull()] as [Any] }
                anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
                anfrage.httpBody = try? JSONSerialization.data(withJSONObject: inhalt)
            }
            guard let (daten, antwort) = try? await URLSession.shared.data(for: anfrage),
                  let status = (antwort as? HTTPURLResponse)?.statusCode else { return nil }
            return (status, daten)
        }
    }

    static func anmelden(benutzer: String, passwort: String, _ senden: Senden) async -> Schritt {
        let start = await senden("/auth/login_flow",
                                 ["client_id": kennung, "redirect_uri": kennung, "handler": "homeassistant"], false)
        guard let start else { return .fehler("keine Verbindung") }
        guard let ablauf = objekt(start.1)?["flow_id"] as? String else { return .fehler("Anmeldung nicht möglich (\(start.0))") }
        return await weiter(ablauf, ["username": benutzer, "password": passwort], senden)
    }

    /// Zweiter Schritt bei Zwei-Faktor-Anmeldung.
    static func bestaetigen(ablauf: String, code: String, _ senden: Senden) async -> Schritt {
        await weiter(ablauf, ["code": code], senden)
    }

    private static func weiter(_ ablauf: String, _ felder: [String: String], _ senden: Senden) async -> Schritt {
        var felder = felder
        felder["client_id"] = kennung
        guard let a = await senden("/auth/login_flow/\(ablauf)", felder, false) else { return .fehler("keine Verbindung") }
        let o = objekt(a.1)
        if o?["type"] as? String == "create_entry", let code = o?["result"] as? String {
            let t = await senden("/auth/token",
                                 ["grant_type": "authorization_code", "code": code, "client_id": kennung], true)
            guard let t, let neu = objekt(t.1)?["refresh_token"] as? String else { return .fehler("kein Token erhalten") }
            return .fertig(neu)
        }
        if let fehler = (o?["errors"] as? [String: Any])?["base"] as? String {
            return .fehler(fehler == "invalid_code" ? "Code falsch" : "Benutzer oder Passwort falsch")
        }
        switch o?["step_id"] as? String {
        case "select_mfa_module": return await weiter(ablauf, ["multi_factor_auth_module": "totp"], senden)
        case "mfa": return .code(ablauf: ablauf)
        default: return .fehler("Anmeldung abgebrochen (\(a.0))")
        }
    }

    enum Zugriff: Equatable { case token(String), abgelehnt, unerreichbar }

    /// Zugriffstoken für die Verbindung; das Erneuerungs-Token holt sich jedes Mal ein frisches.
    static func zugriff(_ gespeichert: String, _ senden: Senden) async -> Zugriff {
        guard gespeichert.hasPrefix(vorsatz) else { return .token(gespeichert) }
        let felder = ["grant_type": "refresh_token", "refresh_token": String(gespeichert.dropFirst(vorsatz.count)),
                      "client_id": kennung]
        guard let a = await senden("/auth/token", felder, true) else { return .unerreichbar }
        if let neu = objekt(a.1)?["access_token"] as? String { return .token(neu) }
        return (400..<500).contains(a.0) ? .abgelehnt : .unerreichbar
    }

    static func widerrufen(_ gespeichert: String, _ senden: Senden) async {
        guard gespeichert.hasPrefix(vorsatz) else { return }
        _ = await senden("/auth/token", ["action": "revoke", "token": String(gespeichert.dropFirst(vorsatz.count))], true)
    }

    private static func objekt(_ daten: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any]
    }
}

struct HAZustand: Equatable, Sendable {
    var wert: String
    var name: String?
    var einheit: String?
    var art: String?
    /// Thermostate: gemessen, eingestellt und die Grenzen dafür.
    var ist: Double?
    var soll: Double?
    var tief: Double?
    var hoch: Double?
    var raster: Double?
    /// In Home Assistant selbst vergebenes Symbol („mdi:…“).
    var zeichen: String?

    /// Aus einem State-Objekt der API.
    static func lesen(_ objekt: Any?) -> (id: String, zustand: HAZustand)? {
        guard let o = objekt as? [String: Any], let id = o["entity_id"] as? String,
              let wert = o["state"] as? String else { return nil }
        let a = o["attributes"] as? [String: Any] ?? [:]
        return (id, HAZustand(wert: wert, name: a["friendly_name"] as? String,
                              einheit: a["unit_of_measurement"] as? String, art: a["device_class"] as? String,
                              ist: a["current_temperature"] as? Double, soll: a["temperature"] as? Double,
                              tief: a["min_temp"] as? Double, hoch: a["max_temp"] as? Double,
                              raster: a["target_temp_step"] as? Double, zeichen: a["icon"] as? String))
    }
}

/// Verbindung über die WebSocket-API: anmelden, alle Zustände holen, Änderungen abonnieren.
@MainActor @Observable
final class HomeAssistant {
    static let aktuell = HomeAssistant()

    private(set) var zustaende: [String: HAZustand] = [:]
    private(set) var verbunden = false
    /// Räume, Etagen und Geräte für die Auswahl.
    private(set) var verzeichnis = HAVerzeichnis()
    /// Laufende Listenanfragen nach Nummer.
    @ObservationIgnored private var listen: [Int: String] = [:]
    @ObservationIgnored private var nachladen: Task<Void, Never>?
    /// Verlauf der letzten 24 Stunden, nur für Entitäten, die auf einer Kachel liegen.
    private(set) var verlauf: [String: [HAPunkt]] = [:]
    @ObservationIgnored private var anfragen: [Int: String] = [:]
    private(set) var meldung = "nicht eingerichtet"

    @ObservationIgnored private var adresse: String?
    @ObservationIgnored private var lauf: Task<Void, Never>?
    @ObservationIgnored private var leitung: URLSessionWebSocketTask?
    @ObservationIgnored private var nummer = 10
    @ObservationIgnored private var pongFehlt = false

    /// Aus „homeassistant.local:8123“, „http://…“ oder „https://…“ wird die WebSocket-Adresse.
    nonisolated static func websocket(_ adresse: String) -> URL? {
        var text = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var teile = URLComponents(string: text), teile.host?.isEmpty == false else { return nil }
        teile.scheme = teile.scheme == "https" || teile.scheme == "wss" ? "wss" : "ws"
        teile.path = "/api/websocket"
        teile.query = nil
        teile.fragment = nil
        return teile.url
    }

    /// Wird jede Sekunde gerufen; verbindet neu, wenn sich die Adresse geändert hat.
    func pruefen(_ neueAdresse: String) {
        guard neueAdresse != adresse else { return }
        verbinden(neueAdresse, token: Zugang.token())
    }

    func verbinden(_ neueAdresse: String, token: String?) {
        trennen()
        adresse = neueAdresse
        guard let url = Self.websocket(neueAdresse) else { meldung = "nicht eingerichtet"; return }
        guard let token, !token.isEmpty else { meldung = "Token fehlt"; return }
        meldung = "verbinde …"
        lauf = Task { [weak self] in
            while !Task.isCancelled {
                switch await HAAnmeldung.zugriff(token, HAAnmeldung.senden(an: neueAdresse)) {
                case let .token(zugriff):
                    guard !Task.isCancelled, await self?.sitzung(url, token: zugriff) == true else { return }
                case .abgelehnt:
                    self?.meldung = "Anmeldung abgelaufen"
                    return
                case .unerreichbar:
                    self?.meldung = "keine Verbindung"
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Nach Ruhezustand oder Netzwechsel; ein abgelehntes Token wird nicht erneut versucht.
    func neuVerbinden() {
        guard lauf != nil, meldung != "Token abgelehnt", meldung != "Anmeldung abgelaufen", let adresse else { return }
        verbinden(adresse, token: Zugang.token())
    }

    func trennen() {
        lauf?.cancel()
        leitung?.cancel(with: .goingAway, reason: nil)
        (lauf, leitung, zustaende, verbunden) = (nil, nil, [:], false)
        (verlauf, anfragen, listen, verzeichnis) = ([:], [:], [:], HAVerzeichnis())
        nachladen?.cancel()
    }

    /// Eine Verbindung bis zum Abbruch. false: nicht erneut versuchen.
    private func sitzung(_ url: URL, token: String) async -> Bool {
        let ws = URLSession.shared.webSocketTask(with: url)
        ws.maximumMessageSize = 64 << 20 // alle Zustände kommen in einer Nachricht
        leitung = ws
        ws.resume()
        // Eine tote Leitung meldet sich oft gar nicht: Bleibt die Antwort aus, abbrechen.
        pongFehlt = false
        let puls = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                if pongFehlt || !verbunden { return ws.cancel() }
                pongFehlt = true
                ws.sendPing { [weak self] fehler in
                    guard fehler == nil else { return ws.cancel() }
                    Task { @MainActor in self?.pongFehlt = false }
                }
            }
        }
        defer {
            puls.cancel()
            ws.cancel(with: .goingAway, reason: nil)
        }
        do {
            while !Task.isCancelled {
                guard case let .string(text) = try await ws.receive(),
                      let n = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
                else { continue }
                switch n["type"] as? String {
                case "auth_required":
                    try await senden(ws, ["type": "auth", "access_token": token])
                case "auth_invalid":
                    // Nicht wiederholen: Home Assistant sperrt nach mehreren Fehlversuchen die Adresse.
                    meldung = "Token abgelehnt"
                    return false
                case "auth_ok":
                    try await senden(ws, ["id": 1, "type": "subscribe_events", "event_type": "state_changed"])
                    try await senden(ws, ["id": 2, "type": "get_states"])
                    verzeichnisHolen()
                    for art in ["area", "floor", "device", "entity"] {
                        nummer += 1
                        abschicken(ws, ["id": nummer, "type": "subscribe_events", "event_type": "\(art)_registry_updated"])
                    }
                default:
                    guard !Task.isCancelled else { return false }
                    verarbeiten(n)
                }
            }
            return false
        } catch {
            guard !Task.isCancelled else { return false }
            if verbunden { NSLog("TouchDeck: Home Assistant getrennt: %@", error.localizedDescription) }
            (zustaende, verbunden, meldung) = ([:], false, "keine Verbindung")
            (verlauf, anfragen, listen) = ([:], [:], [:])
            return true
        }
    }

    private func verzeichnisHolen() {
        guard let leitung else { return }
        for befehl in HAVerzeichnis.befehle {
            nummer += 1
            listen[nummer] = befehl
            abschicken(leitung, ["id": nummer, "type": befehl])
        }
    }

    func verarbeiten(_ n: [String: Any]) {
        if let art = (n["event"] as? [String: Any])?["event_type"] as? String, art.hasSuffix("_registry_updated") {
            // Viele Änderungen kurz nacheinander: nur einmal nachladen.
            nachladen?.cancel()
            nachladen = Task {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { verzeichnisHolen() }
            }
        } else if n["type"] as? String == "result", let nr = n["id"] as? Int, let befehl = listen.removeValue(forKey: nr) {
            // Lehnt eine ältere Version den Befehl ab, bleibt die Gliederung nach Typ.
            if n["success"] as? Bool != false { verzeichnis.lesen(befehl, n["result"]) }
        } else if n["type"] as? String == "result", n["id"] as? Int == 2, let liste = n["result"] as? [Any] {
            zustaende = Dictionary(liste.compactMap { HAZustand.lesen($0) }, uniquingKeysWith: { _, neu in neu })
            (verbunden, meldung) = (true, "verbunden, \(zustaende.count) Entitäten")
        } else if let ereignis = n["event"] as? [String: Any], let daten = ereignis["data"] as? [String: Any],
                  let id = daten["entity_id"] as? String {
            let neu = HAZustand.lesen(daten["new_state"])?.zustand
            zustaende[id] = neu
            if var punkte = verlauf[id] {
                HAVerlauf.anhaengen(HAPunkt(zeit: Date(), wert: neu?.wert ?? ""), an: &punkte)
                verlauf[id] = punkte
            }
        } else if n["type"] as? String == "result", let nr = n["id"] as? Int, let id = anfragen.removeValue(forKey: nr),
                  let ergebnis = n["result"] as? [String: Any] {
            verlauf[id] = HAVerlauf.lesen(ergebnis[id] as? [Any] ?? [])
        }
    }

    func verlaufHolen(_ id: String) {
        guard verbunden, !id.isEmpty, let leitung, verlauf[id] == nil, !anfragen.values.contains(id) else { return }
        nummer += 1
        anfragen[nummer] = id
        let auftrag: [String: Any] = [
            "id": nummer, "type": "history/history_during_period", "entity_ids": [id],
            "start_time": Date(timeIntervalSinceNow: -HAVerlauf.zeitraum).formatted(.iso8601),
            "minimal_response": true, "no_attributes": true, "significant_changes_only": false,
        ]
        abschicken(leitung, auftrag)
    }

    /// Home Assistant verlangt steigende Nummern; eigene Tasks könnten sich überholen, deshalb sofort einreihen.
    private func abschicken(_ ws: URLSessionWebSocketTask, _ objekt: [String: Any]) {
        guard let daten = try? JSONSerialization.data(withJSONObject: objekt) else { return }
        ws.send(.string(String(decoding: daten, as: UTF8.self))) { _ in }
    }

    private func senden(_ ws: URLSessionWebSocketTask, _ objekt: [String: Any]) async throws {
        try await ws.send(.string(String(decoding: try JSONSerialization.data(withJSONObject: objekt), as: UTF8.self)))
    }

    /// Nur Dinge, deren Umschalten harmlos rückgängig zu machen ist; keine Schlösser, Tore oder Rollläden.
    nonisolated static let schaltbar: Set<String> = ["light", "switch", "input_boolean", "fan"]

    /// Was ein Antippen dieser Entität tut; `nil`: nur anzeigen.
    nonisolated static func dienst(_ id: String) -> (domain: String, service: String)? {
        let bereich = String(id.prefix { $0 != "." })
        if schaltbar.contains(bereich) { return ("homeassistant", "toggle") }
        switch bereich {
        case "scene", "script": return (bereich, "turn_on")
        case "button", "input_button": return (bereich, "press")
        default: return nil
        }
    }

    func ausloesen(_ id: String) {
        guard !Sperre.aktiv else { return }
        guard verbunden, let leitung, let dienst = Self.dienst(id) else { return }
        nummer += 1
        let auftrag: [String: Any] = ["id": nummer, "type": "call_service", "domain": dienst.domain,
                                      "service": dienst.service, "target": ["entity_id": id]]
        abschicken(leitung, auftrag)
    }

    func rufen(_ domain: String, _ service: String, _ ids: [String], daten: [String: Any] = [:]) {
        guard !Sperre.aktiv else { return }
        guard verbunden, let leitung, !ids.isEmpty else { return }
        nummer += 1
        var auftrag: [String: Any] = ["id": nummer, "type": "call_service", "domain": domain,
                                      "service": service, "target": ["entity_id": ids]]
        if !daten.isEmpty { auftrag["service_data"] = daten }
        abschicken(leitung, auftrag)
    }

    /// Passende Entitäten zu allen eingegebenen Wörtern, nach Namen sortiert.
    func suchen(_ eingabe: String) -> [String] {
        let woerter = eingabe.lowercased().split(separator: " ")
        return zustaende.filter { id, z in
            let text = (id + " " + (z.name ?? "")).lowercased()
            return woerter.allSatisfy { text.contains($0) }
        }
        .keys.sorted { (zustaende[$0]?.name ?? $0).localizedStandardCompare(zustaende[$1]?.name ?? $1) == .orderedAscending }
    }
}
