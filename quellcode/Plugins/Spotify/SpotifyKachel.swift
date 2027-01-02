import AppKit
import SwiftUI
import TouchDeckKit


/// Player wie die Spotify-Tasten, dazu Bibliothek, Suche und Warteschlange. Antippen öffnet bzw. spielt; gedrückt
/// halten spielt eine Liste sofort oder reiht einen Titel ein. Auf dem Player regelt Halten und Ziehen die Lautstärke.
struct SpotifyKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten

    enum Reiter: String, CaseIterable {
        case playlists, alben, kuenstler, schlange, suche, geraete, warteschlange

        var name: String {
            switch self {
            case .playlists: "Playlists"
            case .alben: "Alben"
            case .kuenstler: "Künstler"
            case .schlange: "Als Nächstes"
            case .suche: "Suche"
            case .geraete: "Geräte"
            case .warteschlange: "Warteschlange"
            }
        }

        /// Gewählte Reiter in der gespeicherten Reihenfolge; ohne Angabe alle.
        static func gezeigt(_ wahl: [String]?) -> [Reiter] {
            guard let wahl else { return [.alben, .kuenstler, .playlists, .warteschlange, .suche, .schlange, .geraete] }
            var gesehen = Set<Reiter>()
            return wahl.compactMap(Reiter.init).filter { gesehen.insert($0).inserted }
        }

        /// Gegenstück zu `gezeigt` für die Einstellungen.
        static func wahl(_ an: [Reiter]) -> [String] { an.map(\.rawValue) }
    }

    @State private var gewaehlt: Reiter?
    /// Geöffnete Listen, die letzte wird gezeigt.
    @State private var weg: [SpotifyWeb.Eintrag] = []
    @State private var liste: [Posten] = []

    /// Zeile der Bibliothek.
    private enum Posten {
        case kopf(String)
        case eintrag(SpotifyWeb.Eintrag)
        case geraet(SpotifyWeb.Geraet)
        /// Kopf einer Künstler-, Album- oder Playlistseite.
        case seite(SpotifyWeb.Eintrag)
        /// Umschalter auf der Künstlerseite.
        case gruppen
        /// „Mehr ›“ zu einer Art oder die nächsten Treffer.
        case mehr(String)
        case gesucht(String)
        /// Eine Zeile im Raster.
        case reihe([SpotifyWeb.Eintrag])
        /// Titel der eigenen Warteschlange und darüber ihre Knöpfe.
        case eingereiht(SpotifyWeb.Eintrag)
        case warteschlangenKopf
    }
    /// „Leeren“ braucht einen zweiten Tipp.
    @State private var wirklichLeeren = false
    @Environment(\.bausteinID) private var baustein
    /// Zählt Bedienungen ohne Zustandswechsel, etwa Blättern.
    @State private var bedient = 0
    /// Suche: `nil` für alles, sonst eine Art.
    @State private var suchart: String?
    @State private var seiten = 1
    /// Auf der Künstlerseite: Alben, Singles oder Compilations.
    @State private var gruppe = "album"
    /// Stelle je Liste, damit „Zurück“ dort weitermacht.
    @State private var lagen: [String: CGFloat] = [:]
    @AppStorage("spotifySuchen") private var gesucht = ""
    @State private var suchwort = ""
    @State private var tasten = false
    @State private var laedt = false
    /// Warum die Liste nicht kam; Antippen versucht es erneut.
    @State private var ladefehler: String?
    @State private var versuch = 0
    /// Zu welcher Ansicht die Liste gehört.
    @State private var geladen = ""

    private var web: SpotifyWeb { SpotifyWeb.aktuell }
    private var id: String { SpotifyWerte.clientID }
    private var reiter: [Reiter] { Reiter.gezeigt(SpotifyWerte.reiter(daten)) }
    private var ansicht: SpotifyAnsicht { SpotifyAnsicht(daten) }
    private var stoebern: SpotifyStoebern { SpotifyStoebern(daten) }
    /// Schrift und Zeilen der Listen.
    private var lu: CGFloat { u * ansicht.schrift.faktor }
    private var merkschluessel: String { "spotifyReiter." + baustein }
    private var angetippt: Reiter? { gewaehlt.flatMap { reiter.contains($0) || $0 == .geraete ? $0 : nil } }
    /// Läuft Musik und ist kein Bereich gewählt, steht dort das Spektrum.
    private var anzeige: Bool { ansicht.rechts != .bibliothek && angetippt == nil && weg.isEmpty
        && (Spotify.aktuell.spielt || Spotify.aktuell.wiedergabe != nil) }
    private var jetzt: Reiter? { anzeige ? nil : angetippt ?? reiter.first }

    private struct Stand: Equatable {
        var reiter: Reiter?
        var weg: [SpotifyWeb.Eintrag]
        var suchwort: String
        var angemeldet: Bool
        var versuch = 0
        var art = ""
    }

    private var listenschluessel: String {
        [jetzt?.rawValue ?? "", weg.last?.uri ?? "", weg.last?.art == "artist" ? gruppe : "",
         jetzt == .suche && weg.isEmpty ? suchwort + (suchart ?? "") : ""].joined(separator: "|")
    }

    var body: some View {
        Glas(waagerecht: 1.2, senkrecht: 1.2) {
            GeometryReader { g in
                if reiter.isEmpty {
                    player(g.size)
                } else if g.size.width > g.size.height * 1.35 {
                    HStack(spacing: 1.2 * u) {
                        // Das Cover so groß, wie Höhe und Breite es zulassen.
                        let anteil: CGFloat = ansicht.cover == .gross ? 0.56 : 0.46
                        let breite = max(min(g.size.width * anteil, g.size.height - (ansicht.cover == .gross ? 15 : 19) * u),
                                         min(g.size.width * 0.36, g.size.height * 0.85))
                        player(CGSize(width: breite, height: g.size.height)).frame(width: breite)
                        bibliothek
                    }
                } else {
                    VStack(spacing: u) {
                        let hoehe = min(g.size.height * 0.24, 13 * u)
                        player(CGSize(width: g.size.width, height: hoehe)).frame(height: hoehe)
                        bibliothek
                    }
                }
            }
            // Innerhalb der Kachel: Hinter ihrer Fläche wäre beides unsichtbar.
            .background(alignment: .bottom) {
                if ansicht.balken == .kachel && anzeige {
                    SpotifyBalken().opacity(0.35).allowsHitTesting(false)
                }
            }
            .background {
                if ansicht.cover == .hintergrund, let bild = Spotify.aktuell.cover {
                    Color.clear.overlay(Image(nsImage: bild).resizable().scaledToFill())
                        .clipShape(RoundedRectangle(cornerRadius: 2 * u)).opacity(0.25).allowsHitTesting(false)
                }
            }
        }
        .task(id: Stand(reiter: jetzt, weg: weg, suchwort: suchwort, angemeldet: web.angemeldet, versuch: versuch,
                        art: (suchart ?? "") + "|" + gruppe + "|" + String(seiten) + "|" + stoebern.sortierung.rawValue
                        + stoebern.umfang.rawValue)) { await laden() }
        .onChange(of: suchwort) { (suchart, seiten) = (nil, 1) }
        // Eine Weile ohne Bedienung: zurück zum Anfang.
        .task(id: Stand(reiter: gewaehlt, weg: weg, suchwort: suchwort, angemeldet: tasten, art: String(bedient))) {
            guard let minuten = Double(stoebern.rueckkehr.rawValue), minuten > 0,
                  gewaehlt != startReiter || !weg.isEmpty, !tasten else { return }
            try? await Task.sleep(for: .seconds(minuten * 60))
            if !Task.isCancelled && Spotify.aktuell.spielt { zurueck() }
        }
        .onAppear { gewaehlt = startReiter }
        .onChange(of: stoebern.start) { gewaehlt = startReiter }
        .onChange(of: gewaehlt) { _, neu in
            if let neu { UserDefaults.standard.set(neu.rawValue, forKey: merkschluessel) }
        }
        .onDisappear { tastaturZeigen(false) }
    }

    // MARK: Player

    /// Breit: Cover links, Titel und Tasten rechts. Sonst untereinander.
    @ViewBuilder private func player(_ g: CGSize) -> some View {
        let sp = Spotify.aktuell
        if g.width > g.height * 1.6 {
            HStack(spacing: 1.2 * u) {
                cover(sp, g.height)
                VStack(spacing: 0.4 * u) {
                    titel(sp)
                    knoepfe(sp, min(g.height * 0.36, 6 * u))
                    if sp.laeuft && ansicht.lautstaerke { LautstaerkeLeiste() }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            let taste = min(g.width / 4.2, g.height * 0.14, 10 * u)
            let fortschritt = g.height > 30 * u ? sp.wiedergabe : nil
            VStack(spacing: 0.8 * u) {
                cover(sp, max(min(g.width, g.height - taste - (fortschritt == nil ? 10 : 15) * u), 4 * u))
                titel(sp)
                if let fortschritt { SpotifyFortschritt(lauf: fortschritt) }
                knoepfe(sp, taste)
                if sp.laeuft && ansicht.lautstaerke { LautstaerkeLeiste() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func titel(_ sp: Spotify) -> some View {
        VStack(spacing: 0) {
            Text(sp.fehler ?? (sp.laeuft ? sp.titel : "Spotify läuft nicht")).schrift(u, 1.8, .bold)
            Text(sp.interpret).schrift(u, 1.5).foregroundStyle(Theme.gedimmt)
        }
        .lineLimit(1)
    }

    private func cover(_ sp: Spotify, _ kante: CGFloat) -> some View {
        Group {
            if let bild = sp.cover {
                Image(nsImage: bild).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: kante * 0.4)).foregroundStyle(Theme.gedimmt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.06))
            }
        }
        .frame(width: kante, height: kante)
        .clipShape(RoundedRectangle(cornerRadius: 1.4 * u))
        .contentShape(Rectangle())
        .modifier(PlayerGeste(tippen: { sp.ausfuehren(.cover) }))
    }

    private func knoepfe(_ sp: Spotify, _ hoehe: CGFloat) -> some View {
        HStack(spacing: 0.8 * u) {
            ForEach([SpotifyAktion.zurueck, .playpause, .vor], id: \.self) { a in
                Image(systemName: a == .zurueck ? "backward.fill" : a == .vor ? "forward.fill" : sp.spielt ? "pause.fill" : "play.fill")
                    .font(.system(size: hoehe * 0.46, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1ED760))
                    .frame(maxWidth: hoehe * 1.5).frame(height: hoehe)
                    .background(Capsule().fill(.white.opacity(0.1)))
                    .contentShape(Capsule())
                    .modifier(PlayerGeste(tippen: {
                        if a == .playpause && !sp.spielt && !Sperre.aktiv { zurAnzeige() }
                        sp.ausfuehren(a)
                    }))
                    .accessibilityLabel(a.name)
            }
        }
    }

    // MARK: Bibliothek

    @ViewBuilder private var bibliothek: some View {
        VStack(spacing: 0.6 * u) {
            if anzeige {
                kopf
                if !web.meldung.isEmpty { Text(web.meldung).schrift(u, 1.4).foregroundStyle(Theme.orange).lineLimit(2) }
                SpotifyAnzeige(ansicht: ansicht) { gewaehlt = .geraete }
                    .environment(\.u, u * ansicht.schrift.faktor)
            } else if !web.angemeldet {
                Text(web.meldung.isEmpty ? "Bibliothek: anmelden unter „App → Plugins → Spotify“" : web.meldung)
                    .schrift(u, 1.7).foregroundStyle(Theme.gedimmt).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                kopf
                if jetzt == .suche && weg.isEmpty {
                    suchfeld
                    if suchwort.count >= 2 { filter }
                }
                if web.verlaufGesperrt && weg.isEmpty && jetzt != .suche && jetzt != .schlange && jetzt != .geraete {
                    Text("Für „zuletzt gehört zuerst“ einmal neu anmelden: App → Plugins → Spotify")
                        .schrift(u, 1.3).foregroundStyle(Theme.orange).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !web.meldung.isEmpty { Text(web.meldung).schrift(u, 1.4).foregroundStyle(Theme.orange).lineLimit(1) }
                GeometryReader { g in
                    let u = lu
                    let spalten = max(2, Int(g.size.width / (17 * u)))
                    let zelle = (g.size.width - CGFloat(spalten - 1) * u) / CGFloat(spalten)
                    let eigene = jetzt == .warteschlange && weg.isEmpty
                    let inhalt = !eigene ? liste : web.eigene.isEmpty ? [] : [.warteschlangenKopf] + web.eigene.map(Posten.eingereiht)
                    let posten = stoebern.darstellung == .raster ? raster(inhalt, spalten) : inhalt
                    // Große Ziele; nur bei wenigen Einträgen werden die Zeilen höher.
                    let hoehe = max(7 * u, min(g.size.height / CGFloat(max(posten.count, 6)), 9 * u))
                    if posten.isEmpty {
                        Text(leer).schrift(u, 1.6).foregroundStyle(Theme.gedimmt).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).padding(.vertical, 2 * u).contentShape(Rectangle())
                            .onTapGesture { if ladefehler != nil { versuch += 1 } }
                    } else {
                        let schluessel = listenschluessel + stoebern.darstellung.rawValue
                        Merkliste(elemente: posten, abstand: 0.4 * u,
                                  versatz: Binding { lagen[schluessel] ?? 0 } set: { lagen[schluessel] = $0 }) { p in
                            switch p {
                            case .kopf: 2.8 * u
                            case .seite: 13 * u
                            case .warteschlangenKopf: 5.4 * u
                            case .gruppen, .mehr, .gesucht: 5.4 * u
                            case .reihe: zelle + 5.4 * u
                            default: hoehe
                            }
                        } schiebt: {
                            tastaturZeigen(false)
                            bedient += 1
                        } zeile: { p in
                            switch p {
                            case let .kopf(text):
                                Text(text.uppercased()).schrift(u, 1.3, .bold).foregroundStyle(Theme.gedimmt)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            case let .eintrag(e): zeile(e, hoehe)
                            case let .geraet(g): geraetZeile(g)
                            case let .seite(e): seitenkopf(e)
                            case .gruppen:
                                wahlleiste([("album", "Alben"), ("single", "Singles und EPs"), ("compilation", "Compilations")],
                                           gewaehlt: gruppe) { gruppe = $0 }
                            case let .mehr(art): mehrZeile(art)
                            case let .gesucht(text): gesuchtZeile(text)
                            case let .eingereiht(e): eingereihtZeile(e, hoehe)
                            case .warteschlangenKopf: warteschlangenKopf
                            case let .reihe(eintraege):
                                HStack(alignment: .top, spacing: u) {
                                    ForEach(eintraege) { e in kachelbild(e, zelle) }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
                if tasten && jetzt == .suche && weg.isEmpty { bildschirmtastatur }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var leer: String {
        if laedt { return "lädt …" }
        if let ladefehler { return ladefehler + " – antippen, um es erneut zu versuchen" }
        if jetzt == .suche && weg.isEmpty && suchwort.count < 2 { return "Suchwort eingeben" }
        if jetzt == .warteschlange { return "Noch leer. Mit + an einem Titel oder Album einreihen." }
        if jetzt == .geraete { return "Spotify meldet kein Gerät. Lautsprecher einmal kurz benutzen, dann erneut öffnen." }
        return "nichts gefunden"
    }

    private var kopf: some View {
        HStack(spacing: 0.5 * u) {
            if let offen = weg.last {
                Label("Zurück", systemImage: "chevron.left").schrift(u, 1.8, .bold).lineLimit(1).fixedSize()
                    .padding(.horizontal, 1.6 * u).frame(height: 4.4 * u)
                    .background(Capsule().fill(.white.opacity(0.12))).contentShape(Capsule())
                    .onTapGesture { weg.removeLast() }
                Text(offen.name).schrift(u, 1.8, .bold).lineLimit(1)
                Spacer(minLength: 0)
            } else {
                Image(systemName: "waveform").schrift(u, 2, .bold).foregroundStyle(anzeige ? Theme.cyan : Theme.gedimmt)
                    .frame(width: 5 * u, height: 4.4 * u).contentShape(Rectangle())
                    .onTapGesture { zurAnzeige() }
                    .accessibilityLabel("Anzeige")
                ForEach(reiter, id: \.self) { r in
                    Text(r.name).schrift(u, 1.5, .bold).lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(jetzt == r ? Theme.cyan : Theme.gedimmt)
                        .frame(maxWidth: .infinity).frame(height: 4.4 * u).contentShape(Rectangle())
                        .onTapGesture {
                            // Noch einmal antippen führt zurück.
                            if angetippt == r { return zurAnzeige() }
                            (gewaehlt, weg) = (r, [])
                            tastaturZeigen(r == .suche)
                        }
                }
            }
            if !anzeige && jetzt != .suche && jetzt != .warteschlange {
                knopf("arrow.clockwise") {
                    web.vergessen()
                    versuch += 1
                }
                .accessibilityLabel("Aktualisieren")
            }
        }
    }

    // MARK: Eigene Warteschlange

    private var warteschlangenKopf: some View {
        HStack(spacing: u) {
            Label("Abspielen", systemImage: "play.fill").schrift(u, 1.7, .bold).lineLimit(1).foregroundStyle(.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Capsule().fill(Color(hex: 0x1ED760))).contentShape(Capsule())
                .onTapGesture {
                    guard let uri = web.warteschlangenURI else { return }
                    Spotify.aktuell.abspielen(uri)
                    if !Sperre.aktiv && stoebern.nachStart == .anzeige { zurAnzeige() }
                }
            Label(wirklichLeeren ? "Wirklich leeren?" : "Leeren", systemImage: "trash")
                .schrift(u, 1.7, .bold).lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Capsule().fill(wirklichLeeren ? Theme.rot.opacity(0.7) : .white.opacity(0.1)))
                .contentShape(Capsule())
                .onTapGesture {
                    if wirklichLeeren { Task { await web.leeren(id) } }
                    wirklichLeeren.toggle()
                }
                .task(id: wirklichLeeren) {
                    guard wirklichLeeren else { return }
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { wirklichLeeren = false }
                }
        }
    }

    private func eingereihtZeile(_ e: SpotifyWeb.Eintrag, _ hoehe: CGFloat) -> some View {
        let u = lu
        let laeuft = e.uri == Spotify.aktuell.wiedergabe?.titelURI
        func taste(_ zeichen: String, _ name: String, _ tun: @escaping () -> Void) -> some View {
            Image(systemName: zeichen).schrift(u, 1.8, .bold)
                .frame(width: 5 * u, height: min(hoehe - 1.2 * u, 5.4 * u))
                .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                .onTapGesture { tun() }
                .accessibilityLabel(name)
        }
        return HStack(spacing: 0.8 * u) {
            HStack(spacing: u) {
                titelbild(e, hoehe - 0.8 * u)
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.name).schrift(u, 1.7, .bold)
                    if !e.unter.isEmpty { Text(e.unter).schrift(u, 1.4).foregroundStyle(Theme.gedimmt) }
                }
                .lineLimit(1)
                .foregroundStyle(laeuft ? Color(hex: 0x1ED760) : Theme.text)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                Spotify.aktuell.abspielen(e.uri, in: web.warteschlangenURI)
                if !Sperre.aktiv && stoebern.nachStart == .anzeige { zurAnzeige() }
            }
            taste("chevron.up", "Nach oben") { Task { await web.verschieben(e, um: -1, id) } }
            taste("chevron.down", "Nach unten") { Task { await web.verschieben(e, um: 1, id) } }
            taste("xmark", "Entfernen") { Task { await web.entfernen(e, id) } }
        }
        .padding(.horizontal, 0.6 * u).frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(laeuft ? 0.12 : 0.06)))
    }

    // MARK: Raster

    /// Aufeinanderfolgende Alben, Künstler und Playlists zu Reihen; Titel bleiben Zeilen.
    private func raster(_ liste: [Posten], _ spalten: Int) -> [Posten] {
        var neu: [Posten] = [], reihe: [SpotifyWeb.Eintrag] = []
        func abschliessen() {
            if !reihe.isEmpty { neu.append(.reihe(reihe)) }
            reihe = []
        }
        for p in liste {
            if case let .eintrag(e) = p, e.art != "track", e.art != "episode" {
                reihe.append(e)
                if reihe.count == spalten { abschliessen() }
            } else {
                abschliessen()
                neu.append(p)
            }
        }
        abschliessen()
        return neu
    }

    private func kachelbild(_ e: SpotifyWeb.Eintrag, _ kante: CGFloat) -> some View {
        let u = lu
        return VStack(spacing: 0.2 * u) {
            titelbild(e, kante)
                .contentShape(Rectangle())
                .onTapGesture { oeffnen(e) }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill").schrift(u, 2, .bold).foregroundStyle(.black)
                        .frame(width: 5 * u, height: 5 * u)
                        .background(Circle().fill(Color(hex: 0x1ED760))).contentShape(Circle())
                        .padding(0.6 * u)
                        .onTapGesture {
                            suchwortMerken()
                            spielen(e)
                        }
                        .accessibilityLabel("\(e.name) abspielen")
                }
                .overlay(alignment: .bottomLeading) {
                    if e.art == "album" {
                        Image(systemName: "plus").schrift(u, 2.2, .bold)
                            .frame(width: 5 * u, height: 5 * u)
                            .background(Circle().fill(.black.opacity(0.65))).contentShape(Circle())
                            .padding(0.6 * u)
                            .onTapGesture { Task { await web.hinzufuegen(e, id) } }
                            .accessibilityLabel("\(e.name) in die Warteschlange")
                    }
                }
            Text(e.name).schrift(u, 1.4, .bold).lineLimit(1)
            Text([e.unter, e.art == "album" ? e.jahr : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .schrift(u, 1.2).foregroundStyle(Theme.gedimmt).lineLimit(1)
        }
        .frame(width: kante)
    }

    private func oeffnen(_ e: SpotifyWeb.Eintrag) {
        tastaturZeigen(false)
        suchwortMerken()
        gruppe = "album"
        weg.append(e)
    }

    // MARK: Seiten und Filter

    private func seitenkopf(_ e: SpotifyWeb.Eintrag) -> some View {
        HStack(spacing: 1.4 * u) {
            titelbild(e, 12 * u)
            VStack(alignment: .leading, spacing: 0.4 * u) {
                Text(e.name).schrift(u, 2.4, .heavy).lineLimit(2).minimumScaleFactor(0.6)
                if e.art != "artist" {
                    Text([e.unter, e.jahr].filter { !$0.isEmpty }.joined(separator: " · "))
                        .schrift(u, 1.6).foregroundStyle(Theme.gedimmt).lineLimit(1)
                }
                HStack(spacing: u) {
                    Label("Abspielen", systemImage: "play.fill").schrift(u, 1.7, .bold).lineLimit(1).fixedSize()
                        .foregroundStyle(.black)
                        .padding(.horizontal, 1.6 * u).frame(height: 4.4 * u)
                        .background(Capsule().fill(Color(hex: 0x1ED760))).contentShape(Capsule())
                        .onTapGesture { spielen(e) }
                    if e.art == "album" {
                        Label("Warteschlange", systemImage: "plus").schrift(u, 1.7, .bold).lineLimit(1).fixedSize()
                            .padding(.horizontal, 1.6 * u).frame(height: 4.4 * u)
                            .background(Capsule().fill(.white.opacity(0.12))).contentShape(Capsule())
                            .onTapGesture { Task { await web.hinzufuegen(e, id) } }
                    }
                    if e.art == "album", let uri = e.kuenstlerURI {
                        Text("Künstler ›").schrift(u, 1.7, .bold).lineLimit(1).fixedSize()
                            .padding(.horizontal, 1.6 * u).frame(height: 4.4 * u)
                            .background(Capsule().fill(.white.opacity(0.12))).contentShape(Capsule())
                            .onTapGesture { kuenstlerOeffnen(uri, e.unter) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private func kuenstlerOeffnen(_ uri: String, _ namen: String) {
        Task {
            let name = namen.components(separatedBy: ", ").first ?? namen
            let e = await web.kuenstler(uri: uri, id) ?? SpotifyWeb.Eintrag(uri: uri, name: name)
            gruppe = "album"
            weg.append(e)
        }
    }

    private var filter: some View {
        wahlleiste([("", "Alle"), ("artist", "Künstler"), ("album", "Alben"), ("track", "Titel"), ("playlist", "Playlists")],
                   gewaehlt: suchart ?? "") { (suchart, seiten) = ($0.isEmpty ? nil : $0, 1) }
            .frame(height: 4.4 * u)
    }

    private func wahlleiste(_ wahl: [(String, String)], gewaehlt: String, _ tun: @escaping (String) -> Void) -> some View {
        HStack(spacing: 0.5 * u) {
            ForEach(wahl, id: \.0) { wert, name in
                Text(name).schrift(u, 1.5, .bold).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(gewaehlt == wert ? .black : Theme.text)
                    .padding(.horizontal, 0.4 * u)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Capsule().fill(gewaehlt == wert ? Color(hex: 0x1ED760) : .white.opacity(0.1)))
                    .contentShape(Capsule())
                    .onTapGesture { tun(wert) }
            }
        }
    }

    private func mehrZeile(_ art: String) -> some View {
        Text(suchart == nil ? "Mehr ›" : "Mehr laden").schrift(u, 1.6, .bold)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(0.08)))
            .contentShape(Rectangle())
            .onTapGesture {
                if suchart == nil { (suchart, seiten) = (art, 1) } else { seiten += 1 }
            }
    }

    /// Frühere Suchen; ein leerer Text löscht sie.
    private func gesuchtZeile(_ text: String) -> some View {
        Label(text.isEmpty ? "Liste löschen" : text, systemImage: text.isEmpty ? "trash" : "clock.arrow.circlepath")
            .schrift(u, 1.7, .bold).lineLimit(1)
            .foregroundStyle(text.isEmpty ? Theme.gedimmt : Theme.text)
            .padding(.horizontal, 1.2 * u)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(0.06)))
            .contentShape(Rectangle())
            .onTapGesture {
                if text.isEmpty {
                    gesucht = ""
                    versuch += 1
                } else {
                    tastaturZeigen(false)
                    suchwort = text
                }
            }
    }

    private func suchwortMerken() {
        let wort = suchwort.trimmingCharacters(in: .whitespaces)
        guard jetzt == .suche, wort.count >= 2 else { return }
        gesucht = ([wort] + gesucht.split(separator: "\n").map(String.init).filter { $0 != wort }).prefix(8).joined(separator: "\n")
    }

    /// Fester Reiter oder der zuletzt benutzte; `nil`: bei Musik die Anzeige, sonst der erste.
    private var startReiter: Reiter? {
        let wunsch = stoebern.start == "zuletzt" ? UserDefaults.standard.string(forKey: merkschluessel) ?? "" : stoebern.start
        return Reiter(rawValue: wunsch).flatMap { reiter.contains($0) ? $0 : nil }
    }

    private func zurueck() {
        tastaturZeigen(false)
        (gewaehlt, weg) = (startReiter, [])
    }

    private func zurAnzeige() {
        tastaturZeigen(false)
        (gewaehlt, weg) = (nil, [])
    }

    private func knopf(_ zeichen: String, _ aktion: @escaping () -> Void) -> some View {
        Image(systemName: zeichen).schrift(u, 1.8, .bold).frame(width: 4.4 * u, height: 3.4 * u)
            .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
            .onTapGesture(perform: aktion)
    }

    private func geraetZeile(_ g: SpotifyWeb.Geraet) -> some View {
        let u = lu
        return HStack(spacing: 1.4 * u) {
            Image(systemName: g.zeichen).schrift(u, 2.2).frame(width: 4 * u)
            Text(g.name).schrift(u, 1.9, .bold).lineLimit(1)
            Spacer(minLength: 0)
            if g.aktiv { Image(systemName: "speaker.wave.2.fill").schrift(u, 1.9) }
        }
        .foregroundStyle(g.aktiv ? Color(hex: 0x1ED760) : Theme.text)
        .padding(.horizontal, 1.2 * u).frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(g.aktiv ? 0.12 : 0.06)))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !g.aktiv else { return zurueck() }
            Task { if await web.uebertragen(auf: g, id) { zurueck() } }
        }
    }

    // MARK: Suche

    private var suchfeld: some View {
        HStack(spacing: 0.8 * u) {
            Image(systemName: "magnifyingglass").schrift(u, 1.7).foregroundStyle(Theme.gedimmt)
            Text(suchwort.isEmpty ? "Titel, Künstler, Album …" : suchwort + (tasten ? "|" : ""))
                .schrift(u, 1.7).foregroundStyle(suchwort.isEmpty ? Theme.gedimmt : Theme.text)
                .lineLimit(1).truncationMode(.head)
            Spacer(minLength: 0)
            if !suchwort.isEmpty {
                Image(systemName: "xmark.circle.fill").schrift(u, 1.9).foregroundStyle(Theme.gedimmt)
                    .frame(width: 3.4 * u, height: 3.4 * u).contentShape(Rectangle())
                    .onTapGesture { suchwort = "" }
            }
        }
        .padding(.horizontal, u).frame(height: 3.8 * u)
        .background(RoundedRectangle(cornerRadius: u).fill(.black.opacity(0.35)))
        .contentShape(Rectangle())
        .onTapGesture { tastaturZeigen(!tasten) }
    }

    private static let reihen = ["1234567890", "qwertzuiopü", "asdfghjklöäß", "yxcvbnm"]

    private var bildschirmtastatur: some View {
        VStack(spacing: 0.4 * u) {
            ForEach(Self.reihen, id: \.self) { reihe in
                HStack(spacing: 0.4 * u) {
                    ForEach(reihe.map(String.init), id: \.self) { z in taste(z) { suchwort += z } }
                    if reihe == Self.reihen.last { taste("⌫") { suchwort = String(suchwort.dropLast()) } }
                }
            }
            HStack(spacing: 0.4 * u) {
                taste("Leerzeichen") { suchwort += " " }
                taste("Fertig") { tastaturZeigen(false) }.frame(width: 12 * u)
            }
        }
    }

    private func taste(_ text: String, _ aktion: @escaping () -> Void) -> some View {
        Text(text).schrift(u, 1.8, .bold).lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity).frame(height: 3.8 * u)
            .background(RoundedRectangle(cornerRadius: 0.7 * u).fill(.white.opacity(0.13)))
            .contentShape(Rectangle())
            .onTapGesture(perform: aktion)
    }

    private func tastaturZeigen(_ an: Bool) {
        guard an else {
            if tasten { Tippen.beenden() }
            tasten = false
            return
        }
        guard !Sperre.aktiv else { return }
        tasten = true
        Tippen.beginnen { e in
            switch e.keyCode {
            case 51: suchwort = String(suchwort.dropLast())
            // Eingabe und Esc schließen die Tastatur.
            case 36, 53, 76: tastaturZeigen(false)
            default:
                // Pfeil- und Funktionstasten liefern Zeichen aus dem privaten Bereich.
                suchwort += (e.characters ?? "").filter { z in z.unicodeScalars.allSatisfy { $0.value >= 32 && !(0xE000...0xF8FF).contains($0.value) } }
            }
        }
    }

    // MARK: Liste

    private func zeile(_ e: SpotifyWeb.Eintrag, _ hoehe: CGFloat) -> some View {
        let u = lu
        let einzeln = e.art == "track" || e.art == "episode"
        let kante = hoehe - 0.8 * u
        let inhalt = HStack(spacing: u) {
            HStack(spacing: u) {
                titelbild(e, kante)
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.name).schrift(u, 1.7, .bold)
                    let unten = [e.unter, e.art == "album" ? e.jahr : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !unten.isEmpty { Text(unten).schrift(u, 1.4).foregroundStyle(Theme.gedimmt) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if einzeln {
                    tastaturZeigen(false)
                    suchwortMerken()
                    spielen(e)
                } else {
                    oeffnen(e)
                }
            }
            if einzeln || e.art == "album" {
                // In die eigene Warteschlange, ohne die laufende Musik zu unterbrechen.
                Image(systemName: "plus").schrift(u, 2, .bold)
                    .frame(width: 5.4 * u, height: min(kante, 5.4 * u))
                    .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                    .onTapGesture { Task { await web.hinzufuegen(e, id) } }
                    .accessibilityLabel("\(e.name) in die Warteschlange")
            }
            if !einzeln {
                // Das ganze Album, den Künstler oder die Playlist abspielen, ohne erst zu öffnen.
                Image(systemName: "play.fill").schrift(u, 2, .bold).foregroundStyle(Color(hex: 0x1ED760))
                    .frame(width: 5.4 * u, height: min(kante, 5.4 * u))
                    .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                    .onTapGesture {
                        suchwortMerken()
                        spielen(e)
                    }
                    .accessibilityLabel("\(e.name) abspielen")
            }
        }
        .padding(.horizontal, 0.6 * u).frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(0.06)))
        return inhalt
    }

    /// Titelbild, bei Künstlern rund; ohne Bild ein Zeichen für die Art.
    private func titelbild(_ e: SpotifyWeb.Eintrag, _ kante: CGFloat) -> some View {
        let u = lu
        return Titelbild(adresse: e.bild) {
            Image(systemName: e.art == "artist" ? "person.fill" : e.art == "album" ? "square.stack" : e.art == "playlist" ? "music.note.list" : "music.note")
                .schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.06))
        }
        .frame(width: kante, height: kante)
        .clipShape(RoundedRectangle(cornerRadius: e.art == "artist" ? kante / 2 : 0.6 * u))
    }

    /// Titel aus einer geöffneten Playlist oder einem Album laufen dort weiter.
    private func spielen(_ e: SpotifyWeb.Eintrag) {
        let kontext = weg.last.flatMap { $0.art != "artist" && e.art == "track" ? $0.uri : nil }
        Spotify.aktuell.abspielen(e.uri, in: kontext)
        web.gestartet(e)
        // Ein Titel aus einem geöffneten Album zählt für das Album.
        if e.art == "track", let offen = weg.last, offen.art == "album" { web.gestartet(offen) }
        // Nach dem Start wieder zur laufenden Musik, wenn gewünscht.
        if !Sperre.aktiv && stoebern.nachStart == .anzeige { zurAnzeige() }
    }

    private func laden() async {
        guard web.angemeldet, let jetzt else { return }
        // Beim Tippen erst suchen, wenn kurz nichts kommt.
        if jetzt == .suche && weg.isEmpty {
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
        laedt = true
        ladefehler = nil
        // Eine abgebrochene Ladung darf den Stand der neuen nicht ändern.
        defer { if !Task.isCancelled { laedt = false } }
        if geladen != listenschluessel { liste = [] }
        // Zuerst der Verlauf: Nach ihm werden Alben, Künstler und Playlists geordnet.
        if weg.isEmpty && jetzt != .suche && jetzt != .schlange && jetzt != .geraete && jetzt != .warteschlange {
            await web.verlaufLesen(id)
        }
        func geholt<T>(_ antwort: [T]?) -> [T] {
            if antwort == nil && !Task.isCancelled { ladefehler = web.meldung.isEmpty ? "Spotify antwortet nicht" : web.meldung }
            return antwort ?? []
        }
        func posten(_ e: [SpotifyWeb.Eintrag], _ kopf: String? = nil) -> [Posten] {
            e.isEmpty ? [] : (kopf.map { [.kopf($0)] } ?? []) + e.map(Posten.eintrag)
        }
        var neu: [Posten] = []
        if let offen = weg.last {
            neu = [.seite(offen)]
            if offen.art == "artist" {
                let werke = geholt(await web.werke(offen, gruppe, id))
                neu.append(.gruppen)
                // Titelbild und Jahr stehen in jeder Zeile, der Name des Künstlers schon oben.
                neu += werke.map { e in
                    var e = e
                    e.unter = ""
                    return .eintrag(e)
                }
            } else {
                // Titel eines Albums tragen kein eigenes Bild.
                neu += geholt(await web.inhalt(offen, id)).map { e in
                    var e = e
                    e.bild = e.bild ?? offen.bild
                    return .eintrag(e)
                }
            }
        } else if jetzt == .warteschlange {
            if !(await web.warteschlangeLesen(id)) && !Task.isCancelled { ladefehler = web.meldung }
        } else {
            let verlauf = web.verlauf
            let stoebern = stoebern
            // Zwei Abschnitte, damit man sieht, wo das zuletzt Gehörte endet.
            func geteilt(_ gehoert: [SpotifyWeb.Eintrag], _ bibliothek: () async -> [SpotifyWeb.Eintrag]) async -> [Posten] {
                if stoebern.umfang == .gehoert { return posten(stoebern.ordnen(gehoert)) }
                let gespeichert = await bibliothek()
                if stoebern.umfang == .gespeichert {
                    let liste = stoebern.sortierung == .gehoert ? SpotifyWeb.sortiert(gespeichert, nach: gehoert.map(\.uri)) : gespeichert
                    return posten(stoebern.ordnen(liste))
                }
                let alle = SpotifyWeb.zuerst(gehoert, gespeichert)
                guard stoebern.sortierung == .gehoert else { return posten(stoebern.ordnen(alle)) }
                return posten(Array(alle.prefix(gehoert.count)), "Zuletzt gehört")
                    + posten(Array(alle.dropFirst(gehoert.count)), "Gespeichert")
            }
            switch jetzt {
            case .playlists:
                let listen = geholt(await web.playlists(id))
                neu = posten(stoebern.sortierung == .gehoert ? SpotifyWeb.sortiert(listen, nach: verlauf.playlists) : stoebern.ordnen(listen))
            case .alben: neu = await geteilt(verlauf.alben) { geholt(await web.alben(id)) }
            case .kuenstler: neu = await geteilt(verlauf.kuenstler) { geholt(await web.kuenstler(id)) }
            case .geraete: neu = geholt(await web.geraete(id)).map(Posten.geraet)
            case .warteschlange: break
            case .schlange: neu = posten(geholt(await web.warteschlange(id)), "Titel")
            case .suche:
                let wort = suchwort.trimmingCharacters(in: .whitespaces)
                if wort.count < 2 {
                    let frueher = gesucht.split(separator: "\n").map(String.init)
                    if !frueher.isEmpty { neu = [.kopf("Zuletzt gesucht")] + frueher.map(Posten.gesucht) + [.gesucht("")] }
                } else if let art = suchart {
                    var treffer: [SpotifyWeb.Eintrag] = []
                    var voll = false
                    for seite in 0..<seiten {
                        let stueck = geholt(await web.suchen(wort, arten: art, ab: seite * 10, id))
                        treffer += stueck
                        voll = stueck.count == 10
                        if !voll { break }
                    }
                    var gesehen = Set<String>()
                    neu = treffer.filter { gesehen.insert($0.uri).inserted }.map(Posten.eintrag)
                    if voll { neu.append(.mehr(art)) }
                } else {
                    let treffer = geholt(await web.suchen(wort, id))
                    for (art, name) in [("artist", "Künstler"), ("album", "Alben"), ("track", "Titel"), ("playlist", "Playlists")] {
                        let davon = treffer.filter { $0.art == art }
                        neu += posten(Array(davon.prefix(3)), name)
                        if davon.count > 3 { neu.append(.mehr(art)) }
                    }
                }
            }
        }
        if !Task.isCancelled { (liste, geladen) = (neu, listenschluessel) }
    }
}

private struct SpotifyFortschritt: View {
    var lauf: Wiedergabe
    @Environment(\.u) private var u

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let stelle = lauf.position(t.date)
            HStack(spacing: u) {
                Text(Wiedergabe.zeit(stelle))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(Color(hex: 0x1ED760)).frame(width: g.size.width * (lauf.dauer > 0 ? stelle / lauf.dauer : 0))
                    }
                }
                .frame(height: 0.9 * u)
                Text("−" + Wiedergabe.zeit(lauf.dauer - stelle))
            }
            .schrift(u, 1.5, .bold).monospacedDigit().foregroundStyle(Theme.gedimmt)
        }
    }
}

/// Leiser, Balken, lauter. Gezogen wird vom jetzigen Wert aus, damit ein Tipp nie auf volle Lautstärke springt.
private struct LautstaerkeLeiste: View {
    @Environment(\.u) private var u
    @State private var beginn: Int?

    var body: some View {
        let sp = Spotify.aktuell
        if let wert = sp.lautstaerke {
            HStack(spacing: 0.8 * u) {
                knopf("speaker.minus.fill", "Leiser") { sp.lautstaerkeSetzen(wert - 5) }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(Color(hex: 0x1ED760)).frame(width: g.size.width * Double(wert) / 100)
                    }
                    .frame(height: 1.2 * u)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: u / 2)
                        .onChanged { d in
                            let start = beginn ?? wert
                            beginn = start
                            sp.lautstaerkeSetzen(start + Int((d.translation.width / max(g.size.width, 1) * 100).rounded()))
                        }
                        .onEnded { _ in beginn = nil })
                }
                knopf("speaker.plus.fill", "Lauter") { sp.lautstaerkeSetzen(wert + 5) }
                Text("\(wert) %").schrift(u, 1.4, .bold).monospacedDigit().foregroundStyle(Theme.gedimmt)
                    .frame(width: 5.5 * u, alignment: .trailing)
            }
            .frame(height: 3.4 * u)
        } else if sp.fern {
            Text("Lautstärke auf diesem Gerät nicht regelbar").schrift(u, 1.3).foregroundStyle(Theme.gedimmt).lineLimit(1)
        }
    }

    private func knopf(_ symbol: String, _ name: String, _ tun: @escaping () -> Void) -> some View {
        Image(systemName: symbol).schrift(u, 1.7, .bold)
            .frame(width: 4.4 * u, height: 3.4 * u)
            .background(Capsule().fill(.white.opacity(0.1)))
            .contentShape(Capsule())
            .onTapGesture { tun() }
            .accessibilityLabel(name)
    }
}

/// Wie auf den Spotify-Tasten: Antippen löst aus, Halten öffnet den Lautstärkeregler, Ziehen stellt ihn.
private struct PlayerGeste: ViewModifier {
    @Environment(\.u) private var u
    var tippen: () -> Void
    @State private var warten: Task<Void, Never>?
    @State private var gehalten = false
    @State private var zug: CGFloat = 0
    @State private var beginn: CGFloat = 0

    func body(content: Content) -> some View {
        content.gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { d in
                if warten == nil {
                    gehalten = false
                    warten = Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        gehalten = true
                        beginn = zug
                        Wirt.reglerOeffnen(Spotify.aktuell.regler)
                    }
                }
                zug = d.translation.height
                if Wirt.reglerOffen() { Wirt.reglerZiehen(zug - beginn, 50 * u) }
            }
            .onEnded { d in
                warten?.cancel()
                warten = nil
                zug = 0
                if gehalten { Wirt.reglerSchliessen() }
                else if hypot(d.translation.width, d.translation.height) < 4 * u { tippen() }
            })
    }
}
