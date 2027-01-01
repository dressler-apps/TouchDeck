import Foundation
import Testing
@testable import TouchDeck
@testable import SpotifyPlugin

@Test func tasteImOrdnerAendern() {
    var seiten = Tastenplan.standard
    Tastenplan.aendern(&seiten, seite: 0, ordner: [20]) { $0["1"] = Taste(art: .adresse, ziel: "https://apple.com") }
    #expect(Tastenplan.feld(seiten, seite: 0, ordner: [20])["1"]?.ziel == "https://apple.com")
    #expect(Tastenplan.feld(seiten, seite: 0, ordner: [20])["0"]?.art == .zurueck)
    #expect(Tastenplan.feld(seiten, seite: 0, ordner: [])["1"]?.titel == "Mail")
}

@Test func webadressen() {
    #expect(Tastenplan.adresse("apple.com")?.absoluteString == "https://apple.com")
    #expect(Tastenplan.adresse("http://nas.local:5000")?.absoluteString == "http://nas.local:5000")
    #expect(Tastenplan.adresse("kein link") == nil)
}

@Test func belegungUeberstehtSpeichern() throws {
    let daten = try JSONEncoder().encode(Config.standard)
    #expect(try JSONDecoder().decode(Config.self, from: daten).seiten == Tastenplan.standard)
}

@Test func spotifyLinks() {
    #expect(Spotify.uri("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc") == "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M")
    #expect(Spotify.uri("https://open.spotify.com/intl-de/album/4aawyAB9vmqN3uQ7FjRGTy") == "spotify:album:4aawyAB9vmqN3uQ7FjRGTy")
    #expect(Spotify.uri("spotify:track:abc123") == "spotify:track:abc123")
    #expect(Spotify.uri("spotify:track:abc\"\ndo shell script \"x") == nil)
    #expect(Spotify.uri("https://apple.com") == nil)
}

@Test func spotifyStand() {
    #expect(Spotify.stand("playing\n70\nTitel\nWer\nhttps://i.scdn.co/x") ==
        Spotify.Stand(spielt: true, lautstaerke: 70, titel: "Titel", interpret: "Wer", cover: "https://i.scdn.co/x"))
    #expect(Spotify.stand("stopped\n0") == Spotify.Stand(spielt: false, lautstaerke: 0))
    #expect(Spotify.stand("") == nil)
}

@Test func kuerzelName() {
    #expect(Kuerzel(code: 1, flags: [.command, .shift], zeichen: "s").name == "⇧⌘S")
    #expect(Kuerzel(code: 123, flags: [.control, .function, .numericPad], zeichen: nil).name == "⌃←")
    #expect(Kuerzel(code: 49, flags: [.option, .capsLock], zeichen: " ").name == "⌥Leertaste")
}

@Test func mehrfachUeberstehtSpeichern() throws {
    let taste = Taste(art: .mehrfach, titel: "Los", schritte: [
        .medien(.stumm), Taste(art: .pause, ziel: "1.5"),
        Taste(art: .kuerzel, kuerzel: Kuerzel(code: 8, flags: .command, zeichen: "c")),
    ])
    #expect(try JSONDecoder().decode(Taste.self, from: JSONEncoder().encode(taste)) == taste)
}

@Test func jedesLayoutHatEigeneTasten() throws {
    var config = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(Config.standard))
    #expect(config.layouts.allSatisfy { $0.tasten == config.seiten })
    config.aktivesLayout = config.layouts[0].id
    config.tasten[0]["1"] = Taste(art: .adresse, ziel: "https://apple.com")
    #expect(config.layouts[0].tasten?[0]["1"]?.ziel == "https://apple.com" && config.layouts[1].tasten == config.seiten)
    #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
}
