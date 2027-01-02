import AppKit
import SwiftUI
import TouchDeckKit

/// Was sich an der Anzeige der laufenden Musik je Kachel einstellen lässt.
struct SpotifyAnsicht: Equatable {
    enum Rechts: String, CaseIterable {
        case titel, naechstes, pegel, bibliothek
        var name: String {
            switch self {
            case .titel: "Titel des Albums"
            case .naechstes: "Als Nächstes"
            case .pegel: "große Pegel"
            case .bibliothek: "nur Bibliothek"
            }
        }
    }
    enum Cover: String, CaseIterable {
        case normal, gross, hintergrund
        var name: String { self == .normal ? "normal" : self == .gross ? "groß" : "zusätzlich als Hintergrund" }
    }
    enum Balken: String, CaseIterable {
        case kachel, gross, streifen, aus
        var name: String { self == .kachel ? "hinter der ganzen Kachel" : self == .gross ? "groß hinter der Liste" : self == .streifen ? "Streifen unten" : "aus" }
    }
    enum Schrift: String, CaseIterable {
        case klein, mittel, gross
        var name: String { self == .gross ? "groß" : rawValue }
        var faktor: CGFloat { self == .klein ? 0.85 : self == .gross ? 1.2 : 1 }
    }

    var rechts = Rechts.titel
    var cover = Cover.normal
    var balken = Balken.kachel
    var schrift = Schrift.mittel
    var lautstaerke = true
    var geraet = true
    /// Gespielte Titel aus der eigenen Warteschlange nehmen.
    var abraeumen = false

    init(_ daten: KachelDaten) {
        rechts = daten.werte["rechts"].flatMap(Rechts.init) ?? .titel
        cover = daten.werte["cover"].flatMap(Cover.init) ?? .normal
        balken = daten.werte["balken"].flatMap(Balken.init) ?? .kachel
        schrift = daten.werte["schrift"].flatMap(Schrift.init) ?? .mittel
        lautstaerke = daten.werte["lautstaerke"] != "aus"
        geraet = daten.werte["geraet"] != "aus"
        abraeumen = daten.werte["abraeumen"] == "an"
    }
}

/// Wie die Bibliothek einer Kachel sich verhält.
struct SpotifyStoebern: Equatable {
    enum Sortierung: String, CaseIterable {
        case gehoert, spotify, name, interpret
        var name: String {
            switch self {
            case .gehoert: "zuletzt gehört zuerst"
            case .spotify: "wie in Spotify"
            case .name: "nach Name"
            case .interpret: "nach Interpret"
            }
        }
    }
    enum Umfang: String, CaseIterable {
        case beides, gehoert, gespeichert
        var name: String {
            switch self {
            case .beides: "zuletzt Gehörtes und Gespeichertes"
            case .gehoert: "nur zuletzt Gehörtes"
            case .gespeichert: "nur Gespeichertes"
            }
        }
    }
    enum Darstellung: String, CaseIterable {
        case liste, raster
        var name: String { self == .liste ? "Liste" : "Raster mit großen Covern" }
    }
    enum NachStart: String, CaseIterable {
        case anzeige, bleiben
        var name: String { self == .anzeige ? "zur laufenden Musik" : "in der Liste bleiben" }
    }
    enum Rueckkehr: String, CaseIterable {
        case nie = "0", zwei = "2", fuenf = "5"
        var name: String { self == .nie ? "nie" : "nach \(rawValue) Minuten" }
    }

    var sortierung: Sortierung
    var umfang: Umfang
    var darstellung: Darstellung
    var nachStart: NachStart
    var rueckkehr: Rueckkehr
    /// „auto“, „zuletzt“ oder ein Reiter.
    var start: String

    init(_ daten: KachelDaten) {
        sortierung = daten.werte["sortierung"].flatMap(Sortierung.init) ?? .gehoert
        umfang = daten.werte["umfang"].flatMap(Umfang.init) ?? .beides
        darstellung = daten.werte["darstellung"].flatMap(Darstellung.init) ?? .liste
        nachStart = daten.werte["nachstart"].flatMap(NachStart.init) ?? .anzeige
        rueckkehr = daten.werte["rueckkehr"].flatMap(Rueckkehr.init) ?? .zwei
        start = daten.werte["start"] ?? "auto"
    }

    /// Ordnet nach Name oder Interpret; sonst bleibt die Reihenfolge.
    func ordnen(_ liste: [SpotifyWeb.Eintrag]) -> [SpotifyWeb.Eintrag] {
        switch sortierung {
        case .name: liste.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .interpret: liste.sorted {
            ($0.unter.isEmpty ? $0.name : $0.unter + " " + $0.name)
                .localizedStandardCompare($1.unter.isEmpty ? $1.name : $1.unter + " " + $1.name) == .orderedAscending
        }
        default: liste
        }
    }
}

/// Rechts neben dem Cover, solange kein Bereich gewählt ist: die Titel des Albums oder was als Nächstes kommt.
/// Titel, Interpret und Fortschritt stehen beim Cover und hier kein zweites Mal.
struct SpotifyAnzeige: View {
    var ansicht: SpotifyAnsicht
    /// Ein Tipp auf das Gerät öffnet die Auswahl.
    var geraeteZeigen: () -> Void
    @Environment(\.u) private var u
    @State private var album: [SpotifyWeb.Eintrag] = []
    @State private var danach: [SpotifyWeb.Eintrag] = []

    private var lauf: Wiedergabe? { Spotify.aktuell.wiedergabe }

    /// Das Album, wenn es selbst läuft oder ohne Zusammenhang gespielt wird und mehr als einen Titel hat;
    /// aus Playlists und Künstlern heraus zählt, was folgt.
    private var zeigtAlbum: Bool {
        if zeigtEigene { return false }
        guard ansicht.rechts == .titel, album.count > 1 else { return false }
        guard let kontext = lauf?.kontext else { return true }
        return kontext == lauf?.albumEintrag?.uri
    }

    /// Läuft die eigene Warteschlange, steht sie ganz da.
    private var zeigtEigene: Bool {
        lauf?.kontext != nil && lauf?.kontext == SpotifyWeb.aktuell.warteschlangenURI && !SpotifyWeb.aktuell.eigene.isEmpty
    }

    private var liste: [SpotifyWeb.Eintrag] {
        if ansicht.rechts == .pegel { return [] }
        if zeigtEigene { return SpotifyWeb.aktuell.eigene }
        if zeigtAlbum { return album }
        var gesehen = Set([lauf?.titelURI ?? ""])
        return danach.filter { gesehen.insert($0.uri).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0.8 * u) {
            kopf
            let liste = liste
            if liste.isEmpty {
                // Ein einzelner Titel: Die Pegel bekommen den ganzen Platz.
                balken.frame(maxHeight: .infinity)
            } else {
                Titelliste(elemente: liste, zeilenhoehe: 5.6 * u, abstand: 0.4 * u,
                           laufend: liste.firstIndex { $0.uri == lauf?.titelURI }) { i, e in zeile(i, e) }
            }
            fuss
            if !liste.isEmpty && ansicht.balken == .streifen {
                balken.frame(height: 7 * u).opacity(0.8)
            }
        }
        // Die Balken liegen hinter Liste und Knöpfen und nutzen die ganze Höhe.
        .background(alignment: .bottom) {
            if ansicht.balken == .gross && !liste.isEmpty { balken.opacity(0.45).allowsHitTesting(false) }
        }
        .padding(.horizontal, 0.6 * u)
        .task(id: lauf?.albumEintrag?.uri) {
            let web = SpotifyWeb.aktuell
            guard web.angemeldet, let offen = lauf?.albumEintrag else { return album = [] }
            let titel = await web.inhalt(offen, SpotifyWerte.clientID) ?? []
            if !Task.isCancelled { album = titel }
        }
        .task(id: lauf?.kontext) {
            let web = SpotifyWeb.aktuell
            if web.angemeldet, lauf?.kontext != nil, lauf?.kontext == web.warteschlangenURI {
                await web.warteschlangeLesen(SpotifyWerte.clientID)
            }
        }
        .onChange(of: lauf?.titelURI) { alt, _ in
            let web = SpotifyWeb.aktuell
            guard ansicht.abraeumen, lauf?.kontext == web.warteschlangenURI, let alt,
                  let gespielt = web.eigene.first(where: { $0.uri == alt }) else { return }
            Task { await web.entfernen(gespielt, SpotifyWerte.clientID) }
        }
        // Die Warteschlange ändert sich mit dem Titel.
        .task(id: lauf?.titelURI) {
            let web = SpotifyWeb.aktuell
            guard web.angemeldet, lauf != nil else { return danach = [] }
            let neu = await web.warteschlange(SpotifyWerte.clientID) ?? []
            if !Task.isCancelled { danach = neu }
        }
    }

    @ViewBuilder private var kopf: some View {
        if let lauf {
            VStack(alignment: .leading, spacing: 0.2 * u) {
                Text(zeigtEigene ? "Warteschlange" : zeigtAlbum || liste.isEmpty ? lauf.album : "Als Nächstes").schrift(u, 2.4, .heavy).lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(zeigtAlbum || liste.isEmpty ? [lauf.albumEintrag?.unter ?? "", lauf.jahr].filter { !$0.isEmpty }.joined(separator: " · ")
                     : "aus " + lauf.album)
                    .schrift(u, 1.6).foregroundStyle(Theme.gedimmt).lineLimit(1)
            }
        }
    }

    private func zeile(_ i: Int, _ e: SpotifyWeb.Eintrag) -> some View {
        let jetzt = e.uri == lauf?.titelURI
        return HStack(spacing: u) {
            Group {
                if jetzt {
                    Image(systemName: lauf?.spielt == true ? "speaker.wave.2.fill" : "pause.fill").schrift(u, 1.6)
                } else {
                    Text("\(i + 1)").schrift(u, 1.6).monospacedDigit().foregroundStyle(Theme.gedimmt)
                }
            }
            .frame(width: 3.4 * u)
            VStack(alignment: .leading, spacing: 0) {
                Text(e.name).schrift(u, 1.8, jetzt ? .heavy : .bold)
                if !zeigtAlbum && !e.unter.isEmpty { Text(e.unter).schrift(u, 1.3).foregroundStyle(Theme.gedimmt) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let dauer = e.dauer { Text(Wiedergabe.zeit(dauer)).schrift(u, 1.5).monospacedDigit().foregroundStyle(Theme.gedimmt) }
            if !zeigtEigene {
                Image(systemName: "plus").schrift(u, 1.8, .bold)
                    .frame(width: 4.4 * u).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .onTapGesture { Task { await SpotifyWeb.aktuell.hinzufuegen(e, SpotifyWerte.clientID) } }
                    .accessibilityLabel("\(e.name) in die Warteschlange")
            }
        }
        .foregroundStyle(jetzt ? Color(hex: 0x1ED760) : Theme.text)
        .padding(.horizontal, 0.8 * u).frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(jetzt ? 0.12 : 0.05)))
        .contentShape(Rectangle())
        .onTapGesture {
            // Innerhalb des Albums oder der Playlist, damit es danach dort weitergeht.
            let kontext = zeigtEigene ? SpotifyWeb.aktuell.warteschlangenURI : zeigtAlbum ? lauf?.albumEintrag?.uri
                : lauf?.kontext.flatMap { $0.contains(":artist:") ? nil : $0 }
            Spotify.aktuell.abspielen(e.uri, in: kontext)
        }
    }

    /// Wo es spielt und woher die Balken kommen.
    @ViewBuilder private var fuss: some View {
        HStack(spacing: u) {
            if ansicht.geraet {
                knopf(lauf.map { $0.geraet.isEmpty ? "Gerät wählen" : $0.geraet } ?? "Gerät wählen", "hifispeaker.fill") {
                    geraeteZeigen()
                }
            }
            Spacer(minLength: 0)
            // Vom eigenen Mac kommen die Pegel ohnehin echt.
            if lauf?.fern == true && ansicht.balken != .aus {
                let m = Mithoeren.aktuell
                if m.verweigert && m.an {
                    knopf("Mikrofon nicht erlaubt ›", "mic.slash") { Wirt.freigabenZeigen() }
                } else if m.an {
                    knopf((m.geraetName.isEmpty ? "Mikrofon" : m.geraetName) + " ›", "mic.fill") { m.wechseln() }
                    knopf("Aus", "xmark") { m.schalten(false) }
                } else {
                    knopf("Mithören", "mic") { m.schalten(true) }
                }
            }
        }
    }

    @ViewBuilder private var balken: some View {
        // Hinter der ganzen Kachel zeichnet sie die Kachel selbst.
        if ansicht.balken == .aus || ansicht.balken == .kachel { Color.clear } else { SpotifyBalken() }
    }

    private func knopf(_ text: String, _ symbol: String, _ tun: @escaping () -> Void) -> some View {
        Label(text, systemImage: symbol)
            .schrift(u, 1.5, .bold).lineLimit(1)
            .padding(.horizontal, 1.2 * u).padding(.vertical, 0.7 * u)
            .background(Capsule().fill(.white.opacity(0.10)))
            .contentShape(Capsule())
            .onTapGesture { if !Sperre.aktiv { tun() } }
    }
}

/// Die Pegel: vom Mac, aus dem Raum oder nachempfunden.
struct SpotifyBalken: View {
    /// Der Ton kommt aus diesem Mac: Die Balken folgen ihm dann wirklich.
    @State private var hier = false

    var body: some View {
        ZStack {
            if hier {
                TonspektrumAnsicht()
            } else if let lauf = Spotify.aktuell.wiedergabe {
                if Mithoeren.aktuell.an && !Mithoeren.aktuell.verweigert && lauf.spielt {
                    MithoerBalken()
                } else {
                    // Angehalten bleibt die Stelle stehen, dann ändert sich auch nichts am Bild.
                    Pegelbalken { Wiedergabe.nachempfunden(titel: lauf.titel, stelle: lauf.position(Date())) }
                }
            } else {
                Color.clear
            }
        }
        .task {
            while !Task.isCancelled {
                hier = Tonspektrum.aktuell.spotifyGibtTonAus
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// Wie `Schiebeliste`, zeigt aber von selbst den laufenden Titel.
private struct Titelliste<Zeile: View>: View {
    var elemente: [SpotifyWeb.Eintrag]
    var zeilenhoehe: CGFloat
    var abstand: CGFloat
    var laufend: Int?
    @ViewBuilder var zeile: (Int, SpotifyWeb.Eintrag) -> Zeile
    @Environment(\.u) private var u
    @State private var versatz: CGFloat?
    @State private var beginn: CGFloat?

    var body: some View {
        GeometryReader { g in
            let schritt = zeilenhoehe + abstand
            let ende = max(CGFloat(elemente.count) * schritt - abstand - g.size.height, 0)
            // Nicht geschoben: den laufenden Titel als dritten zeigen.
            let v = min(max(versatz ?? CGFloat((laufend ?? 0) - 2) * schritt, 0), ende)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(elemente.indices.filter { CGFloat($0 + 1) * schritt > v && CGFloat($0) * schritt < v + g.size.height }, id: \.self) { i in
                    zeile(i, elemente[i]).frame(width: g.size.width, height: zeilenhoehe).offset(y: CGFloat(i) * schritt - v)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .clipped()
            .highPriorityGesture(DragGesture(minimumDistance: max(10, 2 * u), coordinateSpace: .global)
                .onChanged { d in
                    let start = beginn ?? v
                    beginn = start
                    versatz = min(max(start - d.translation.height, 0), ende)
                }
                .onEnded { _ in beginn = nil })
            .background(Mausrad { d in versatz = min(max(v - d * 600, 0), ende) })
        }
        // Mit dem nächsten Titel wieder dorthin springen.
        .onChange(of: laufend) { versatz = nil }
    }
}
