import Foundation
import TouchDeckKit

/// Die eigene Warteschlange ist eine private Playlist in Spotify: Sie spielt auf jedem Gerät weiter, auch ohne
/// TouchDeck, und lässt sich ändern. Spotifys eingebaute Warteschlange kann nur Titel anhängen.
extension SpotifyWeb {
    static let warteschlangenName = "TouchDeck Warteschlange"
    private static let warteschlangenSchluessel = "spotifyWarteschlange"

    /// Kennung der Playlist; leer, solange noch nichts eingereiht wurde.
    var warteschlangenKennung: String { UserDefaults.standard.string(forKey: Self.warteschlangenSchluessel) ?? "" }
    var warteschlangenURI: String? { warteschlangenKennung.isEmpty ? nil : "spotify:playlist:" + warteschlangenKennung }

    /// Den Stand aus Spotify holen. `false`: ging nicht, der Grund steht in `meldung`.
    @discardableResult
    func warteschlangeLesen(_ id: String) async -> Bool {
        guard !warteschlangenKennung.isEmpty else { eigene = []; return true }
        guard let liste = await seite("playlists/\(warteschlangenKennung)/items", ["limit": "50"], id) else { return false }
        eigene = liste
        return true
    }

    private func anlegen(_ id: String) async -> Bool {
        let w = await anfragen("POST", "me/playlists", [:],
                               koerper: ["name": Self.warteschlangenName, "public": false,
                                         "description": "Wird von TouchDeck gefüllt."], clientID: id)
        guard let kennung = (w as? [String: Any])?["id"] as? String else { return false }
        UserDefaults.standard.set(kennung, forKey: Self.warteschlangenSchluessel)
        eigene = []
        return true
    }

    /// Ein Titel oder ein ganzes Album ans Ende. Was schon drinsteht, kommt nicht doppelt.
    func hinzufuegen(_ e: Eintrag, _ id: String) async {
        guard !Sperre.aktiv else { return }
        let titel = e.art == "album" ? await inhalt(e, id)?.map { t in
            var t = t
            t.bild = t.bild ?? e.bild
            return t
        } : [e]
        guard let titel else { return }
        // In Spotify gelöschte oder geänderte Liste: erst den Stand holen, notfalls neu anlegen.
        var da = false
        if !warteschlangenKennung.isEmpty { da = await warteschlangeLesen(id) }
        if !da {
            if !warteschlangenKennung.isEmpty && !meldung.hasPrefix("Nicht gefunden") { return }
            guard await anlegen(id) else { return neuAnmeldenMelden() }
        }
        var bekannt = Set(eigene.map(\.uri))
        let neu = titel.filter { bekannt.insert($0.uri).inserted }
        guard !neu.isEmpty else { meldung = "„\(e.name)“ steht schon in der Warteschlange"; return }
        for anfang in stride(from: 0, to: neu.count, by: 100) {
            let stueck = Array(neu[anfang..<min(anfang + 100, neu.count)])
            guard await anfragen("POST", "playlists/\(warteschlangenKennung)/items", [:],
                                 koerper: ["uris": stueck.map(\.uri)], clientID: id) != nil else { return neuAnmeldenMelden() }
            eigene += stueck
        }
        meldung = neu.count == 1 ? "„\(neu[0].name)“ eingereiht" : "\(neu.count) Titel eingereiht"
    }

    private func neuAnmeldenMelden() {
        if meldung.hasPrefix("Spotify erlaubt das nicht") {
            meldung = "Für die Warteschlange einmal neu anmelden: App → Plugins → Spotify"
        }
    }

    /// Ändern sofort zeigen; geht es schief, gilt wieder der Stand von Spotify.
    private func aendern(_ neu: [Eintrag], _ methode: String, _ koerper: [String: Any], _ id: String) async {
        guard !Sperre.aktiv, !warteschlangenKennung.isEmpty else { return }
        eigene = neu
        if await anfragen(methode, "playlists/\(warteschlangenKennung)/items", [:], koerper: koerper, clientID: id) == nil {
            neuAnmeldenMelden()
            let grund = meldung
            await warteschlangeLesen(id)
            meldung = grund
        }
    }

    func entfernen(_ e: Eintrag, _ id: String) async {
        await aendern(eigene.filter { $0.uri != e.uri }, "DELETE", ["items": [["uri": e.uri]]], id)
    }

    /// Um einen Platz nach oben oder unten.
    func verschieben(_ e: Eintrag, um schritt: Int, _ id: String) async {
        guard let (neu, von, vor) = Self.verschoben(eigene, e.uri, um: schritt) else { return }
        await aendern(neu, "PUT", ["range_start": von, "insert_before": vor], id)
    }

    /// Neue Reihenfolge und die Angaben, wie Spotify sie erwartet: `insert_before` zählt vor dem Herausnehmen.
    nonisolated static func verschoben(_ liste: [Eintrag], _ uri: String, um schritt: Int) -> ([Eintrag], Int, Int)? {
        guard let von = liste.firstIndex(where: { $0.uri == uri }) else { return nil }
        let nach = von + schritt
        guard schritt != 0, liste.indices.contains(nach) else { return nil }
        var neu = liste
        neu.insert(neu.remove(at: von), at: nach)
        return (neu, von, schritt > 0 ? nach + 1 : nach)
    }

    func leeren(_ id: String) async {
        await aendern([], "PUT", ["uris": [String]()], id)
    }
}
