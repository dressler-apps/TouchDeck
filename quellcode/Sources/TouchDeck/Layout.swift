import Foundation

/// Ein Baustein der linken Seite: was er zeigt und wo er im Raster liegt.
struct Baustein: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var x: Int
    var y: Int
    var w: Int
    var h: Int
    var kachel: Kachel
    /// Ohne Mischpult: dieses Modul steht dann an der Stelle.
    var ersatz: Kachel?
    /// Ohne Mischpult: der Baustein verschwindet, die Nachbarn füllen den Platz.
    var weicht: Bool?
    /// Gilt auf allen Seiten des Layouts (siehe `Layout.gemeinsam`).
    var alle: Bool?

    func ueberlappt(_ a: Baustein) -> Bool {
        x < a.x + a.w && a.x < x + w && y < a.y + a.h && a.y < y + h
    }
}

struct Layout: Codable, Equatable, Identifiable {
    var kacheln: [Kachel] { (bausteine + (gemeinsam ?? [])).map(\.kachel) }

    var id = UUID().uuidString
    var name: String
    /// Seitenverhältnis des Fensters: „8:3“ (ohne Angabe), „16:9“, „16:10“, „frei“ oder „hochkant“.
    var format: String?
    var bausteine: [Baustein] = []
    /// Belegung der Tasten rechts; jedes Layout hat seine eigene.
    var tasten: [Tastenfeld]?
    /// Seite 2 und folgende; `bausteine` und `tasten` sind die erste (siehe `Seite`).
    var weitere: [Seite]?
    /// Bausteine, die auf jeder Seite stehen. Ein Tastenfeld darunter zeigt überall die Tasten der ersten Seite.
    var gemeinsam: [Baustein]?
    /// Ohne Mischpult wird stattdessen dieses Layout gezeigt (Kennung).
    var ohnePult: String?

    var istHochkant: Bool { format == Self.hochkant }
    var spalten: Int { istHochkant ? Raster.nebenTasten : Raster.spalten }
    var zeilen: Int { istHochkant ? Raster.zeilenHochkant : Raster.zeilen }

    static let hochkant = "hochkant"
    static let formate = ["8:3", "16:9", "16:10", "frei", hochkant]

    /// Wechselt das Format. Zwischen quer und hochkant ziehen die Bausteine um: Was links neben den Tasten liegt,
    /// bleibt oben stehen; alles rechts davon kommt darunter (und beim Wechsel zurück wieder nach rechts).
    func mitFormat(_ neu: String?) -> Layout {
        var l = self
        l.format = neu
        guard l.istHochkant != istHochkant else { return l }
        // Seite für Seite mit dem, was auf allen steht; dessen neue Lage gibt die erste vor.
        let seiten = (0..<seitenzahl).map { i -> Layout in
            var einzeln = blatt(i)
            (einzeln.weitere, einzeln.gemeinsam) = (nil, nil)
            return einzeln.umgebaut(neu)
        }
        let fest = Set((gemeinsam ?? []).map(\.id))
        l.bausteine = seiten[0].bausteine.filter { !fest.contains($0.id) }
        l.weitere = weitere?.enumerated().map { n, s in
            Seite(bausteine: seiten[n + 1].bausteine.filter { !fest.contains($0.id) }, tasten: s.tasten)
        }
        l.gemeinsam = gemeinsam == nil ? nil : seiten[0].bausteine.filter { fest.contains($0.id) }
        return l
    }

    /// Eine einzelne Seite ins andere Format bringen.
    private func umgebaut(_ neu: String?) -> Layout {
        var l = self
        l.format = neu
        // Alter und neuer Bereich der Bausteine, die umziehen müssen.
        let bleibt: (Baustein) -> Bool = istHochkant
            ? { $0.y + $0.h <= Raster.zeilen }
            : { $0.x + $0.w <= Raster.nebenTasten }
        let rest = bausteine.filter { !bleibt($0) }
        guard let x0 = rest.map(\.x).min(), let x1 = rest.map({ $0.x + $0.w }).max(),
              let y0 = rest.map(\.y).min(), let y1 = rest.map({ $0.y + $0.h }).max() else { return l }
        let ziel = l.istHochkant
            ? (x: 0, y: Raster.zeilen, w: Raster.nebenTasten, h: Raster.zeilenHochkant - Raster.zeilen)
            : (x: Raster.nebenTasten, y: 0, w: Raster.spalten - Raster.nebenTasten, h: Raster.zeilen)
        // Kanten statt Größen umrechnen, damit Nachbarn sich nicht überlappen.
        func kante(_ v: Int, _ von: Int, _ bis: Int, _ anfang: Int, _ laenge: Int) -> Int {
            anfang + Int((Double(v - von) / Double(bis - von) * Double(laenge)).rounded())
        }
        l.bausteine = bausteine.map { b in
            guard !bleibt(b) else { return b }
            var n = b
            n.x = kante(b.x, x0, x1, ziel.x, ziel.w)
            n.y = kante(b.y, y0, y1, ziel.y, ziel.h)
            n.w = kante(b.x + b.w, x0, x1, ziel.x, ziel.w) - n.x
            n.h = kante(b.y + b.h, y0, y1, ziel.y, ziel.h) - n.y
            return n
        }
        return l
    }

    /// Passt der Baustein ins Raster, ohne einen anderen zu verdecken?
    func frei(_ b: Baustein) -> Bool {
        b.x >= 0 && b.y >= 0 && b.w >= Raster.kleinste && b.h >= Raster.kleinste
            && b.x + b.w <= spalten && b.y + b.h <= zeilen
            && !bausteine.contains { $0.id != b.id && $0.ueberlappt(b) }
    }

    /// Das Layout mit dem Baustein an neuer Stelle. Liegt dort genau ein anderer, tauschen beide die Plätze.
    func mit(_ b: Baustein) -> Layout? {
        guard let i = bausteine.firstIndex(where: { $0.id == b.id }) else { return nil }
        var neu = self
        if frei(b) {
            neu.bausteine[i] = b
            return neu
        }
        let alt = bausteine[i]
        let belegt = bausteine.filter { $0.id != b.id && $0.ueberlappt(b) }
        guard b.w == alt.w, b.h == alt.h, belegt.count == 1,
              let j = bausteine.firstIndex(where: { $0.id == belegt[0].id }) else { return nil }
        var mein = alt, anderer = belegt[0]
        (mein.x, mein.y, anderer.x, anderer.y) = (anderer.x, anderer.y, alt.x, alt.y)
        neu.bausteine[i] = mein
        neu.bausteine[j] = anderer
        return neu.frei(mein) && neu.frei(anderer) ? neu : nil
    }

    /// Die Anordnung ohne Mischpult: Ersatzmodule eingesetzt, freigegebener Platz an die Nachbarn verteilt.
    /// Gewachsen wird nur in freigewordene Felder, erst in die Breite, dann in die Höhe.
    func ohneMischpult() -> Layout {
        struct Feld: Hashable { var x, y: Int }
        func felder(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> [Feld] {
            (x..<x + w).flatMap { sx in (y..<y + h).map { Feld(x: sx, y: $0) } }
        }
        var neu = self
        var offen = Set<Feld>()
        neu.bausteine = bausteine.compactMap { b in
            var b = b
            if let ersatz = b.ersatz {
                b.kachel = ersatz
            } else if b.weicht == true {
                offen.formUnion(felder(b.x, b.y, b.w, b.h))
                return nil
            }
            return b
        }
        // Die Tastenfelder zuletzt: sie bekommen nur, was kein Modul füllen kann.
        for (tasten, waagrecht) in [(false, true), (false, false), (true, true), (true, false)] {
            var gewachsen = true
            while gewachsen && !offen.isEmpty {
                gewachsen = false
                for i in neu.bausteine.indices where (neu.bausteine[i].kachel.typ == .tasten) == tasten {
                    for vor in [false, true] {
                        let b = neu.bausteine[i]
                        let streifen = waagrecht
                            ? felder(vor ? b.x - 1 : b.x + b.w, b.y, 1, b.h)
                            : felder(b.x, vor ? b.y - 1 : b.y + b.h, b.w, 1)
                        guard offen.isSuperset(of: streifen) else { continue }
                        offen.subtract(streifen)
                        if waagrecht {
                            neu.bausteine[i].w += 1
                            if vor { neu.bausteine[i].x -= 1 }
                        } else {
                            neu.bausteine[i].h += 1
                            if vor { neu.bausteine[i].y -= 1 }
                        }
                        gewachsen = true
                    }
                }
            }
        }
        return neu
    }

    /// Erste freie Stelle; bei Platzmangel wird der Baustein kleiner.
    func platz(fuer kachel: Kachel, w: Int, h: Int) -> Baustein? {
        for (bw, bh) in [(w, h), (w, max(h / 2, Raster.kleinste)), (Raster.kleinste + 1, Raster.kleinste + 1)] {
            for y in 0...(zeilen - bh) {
                for x in 0...max(spalten - bw, 0) {
                    let b = Baustein(x: x, y: y, w: bw, h: bh, kachel: kachel)
                    if frei(b) { return b }
                }
            }
        }
        return nil
    }
}

enum Raster {
    static let zeilen = 20
    /// Hochkant: oben die Kacheln wie quer, darunter Platz für die Tasten.
    static let zeilenHochkant = 48
    static let kleinste = 2
    static let spalten = 38
    /// Breite neben dem Tastenfeld.
    static let nebenTasten = 24

    /// Das gewohnte Tastenfeld rechts.
    static func tastenfeld() -> Baustein {
        Baustein(x: nebenTasten, y: 0, w: spalten - nebenTasten, h: zeilen, kachel: Kachel(typ: .tasten))
    }

    /// Die frühere Anordnung in drei Zeilen als Bausteine.
    static func ausZeilen(_ zeilen: [[Kachel]]) -> [Baustein] {
        let lagen = [(y: 0, h: 5), (y: 5, h: 10), (y: 15, h: 5)]
        return zip(zeilen, lagen).flatMap { kacheln, lage -> [Baustein] in
            let summe = kacheln.reduce(0) { $0 + $1.gewicht }
            var davor = 0.0
            return kacheln.map { k in
                let von = Int((davor / summe * 24).rounded())
                davor += k.gewicht
                let bis = Int((davor / summe * 24).rounded())
                return Baustein(x: von, y: lage.y, w: max(bis - von, 1), h: lage.h, kachel: k)
            }
        }
    }

    /// Oben Meterbridge und Ansichtstasten, darunter die Faderbank. Bis 16 Züge bleiben
    /// die Tasten rechts, darüber gibt es das Layout ohne sie.
    static func kanalzuege(_ erste: Int, _ anzahl: Int) -> [Baustein] {
        let tasten = anzahl <= 16
        let platz = tasten ? nebenTasten : spalten
        let kopf = 7, wahl = 6
        let bank = SQRegler(bereiche: [SQBereich(von: erste, bis: erste + anzahl - 1)])
        return [
            Baustein(x: 0, y: 0, w: platz - wahl, h: kopf, kachel: Kachel(typ: .sqBridge, sq: SQRegler())),
            Baustein(x: platz - wahl, y: 0, w: wahl, h: kopf, kachel: Kachel(typ: .sqAnsicht, sq: SQRegler())),
            Baustein(x: 0, y: kopf, w: platz, h: zeilen - kopf, kachel: Kachel(typ: .sqBank, sq: bank)),
        ] + (tasten ? [tastenfeld()] : [])
    }

    /// Ausgangslayout zum Mischen: die Eingänge 1 bis 16.
    static func mischen(hochkant: Bool = false) -> Layout {
        guard hochkant else { return Layout(name: "SQ Mischen", bausteine: kanalzuege(1, 16)) }
        // Hochkant: Fader hoch, die Tasten darunter statt daneben.
        let kopf = 7, wahl = 6, tastenAb = 35
        let bank = SQRegler(bereiche: [SQBereich(von: 1, bis: 16)])
        return Layout(name: "SQ Mischen", format: Layout.hochkant, bausteine: [
            Baustein(x: 0, y: 0, w: nebenTasten - wahl, h: kopf, kachel: Kachel(typ: .sqBridge, sq: SQRegler())),
            Baustein(x: nebenTasten - wahl, y: 0, w: wahl, h: kopf, kachel: Kachel(typ: .sqAnsicht, sq: SQRegler())),
            Baustein(x: 0, y: kopf, w: nebenTasten, h: tastenAb - kopf, kachel: Kachel(typ: .sqBank, sq: bank)),
            Baustein(x: 0, y: tastenAb, w: nebenTasten, h: zeilenHochkant - tastenAb, kachel: Kachel(typ: .tasten)),
        ])
    }
}

/// Eine Taste des Bausteins „SQ-Mix & Layer“.
struct SQAnsichtTaste: Codable, Equatable, Hashable, Sendable {
    enum Art: String, Codable, Sendable { case mix, geraet, layer, softkey }
    var art: Art
    /// SoftKey: 0 = Tap Tempo, 1…16.
    /// Mix: 0 = LR, 1…12 Aux, 13…16 FX-Send. Gerät: Platz im FX-Rack 0…7. Layer: 0 = A … 5 = F.
    var nummer: Int
    var titel: String?

    var bezeichnung: String {
        switch art {
        case .mix: nummer == 0 ? "LR" : nummer > 12 ? "FX \(nummer - 12)" : "Aux \(nummer)"
        case .geraet: "FX-Gerät \(nummer + 1)"
        case .layer: "Layer " + SQLayer.namen[min(max(nummer, 0), 5)]
        case .softkey: nummer == 0 ? "Tap Tempo" : "SoftKey \(nummer)"
        }
    }

    /// Tasten derselben Gruppe stehen zusammen in einer Reihe.
    var gruppe: Int { art == .mix ? (nummer > 12 ? 1 : 0) : art == .layer ? 2 : art == .geraet ? 3 : 4 }

    /// Alle, die es gibt, in der Reihenfolge am Pult.
    static var alle: [SQAnsichtTaste] {
        (0...16).map { .init(art: .mix, nummer: $0) } + (0..<6).map { .init(art: .layer, nummer: $0) }
            + (0..<8).map { .init(art: .geraet, nummer: $0) }
    }
}

/// Einstellungen eines Faders.
struct SQRegler: Codable, Equatable {
    var art = SQArt.input
    var nummer = 1
    /// 0 = Hauptfader, 1…12 = Anteil auf diesem Aux.
    var aux = 0
    var meter = true
    var mute = true
    /// Gesperrte Fader zeigen nur an.
    var gesperrt = false
    var eq = true
    var gain = true
    var pan = true
    /// Meterbridge: was sie abbildet, der Reihe nach.
    var bereiche = [SQBereich(ebene: 4), SQBereich(ebene: 5)]
    /// SQ-Kachel: zweiter Kanal eines Stereo-Paars.
    var zweiter: Int?
    /// SQ-Kachel: Gesten; ohne Angabe gelten die Vorgaben.
    var tippen: SQGeste?
    var doppelt: SQGeste?
    var halten: SQGeste?
    /// Faderbank: einzeln zugewiesene Plätze; ohne sie gelten die Bereiche.
    var plaetze: [SQPlatz]?
    /// Ansichtstasten: so viele Monitor- und FX-Wege.
    var mon = 4
    var fx = 4
    /// Ansichtstasten: Namen vom Pult, Tasten je Reihe.
    var namen = true
    var proZeile = 6
    /// Ansichtstasten: Plätze im FX-Rack (0…7) als Direkttasten; ohne Angabe alle belegten.
    var geraete: [Int]?
    /// Mix- und Layer-Tasten: Taste für LR und Anzahl der Layer-Tasten.
    var lr = true
    var ebenen = 6
    /// Einzeln belegte Tasten; ohne sie gelten die Anzahlen.
    var ansichten: [SQAnsichtTaste]?
    /// Layer-Tasten schalten auch die Ebene am Pult; eine Ebenenwahl am Pult wird übernommen.
    var pultSchalten: Bool?
    var pultFolgen: Bool?
    /// Faderbank und Meterbridge zeigen den gewählten Layer.
    var folgtLayer: Bool?
    /// Kanalzug, Bank: zusätzliche Tasten Sel und (bei Mix-Mastern) Sends on Fader.
    var selTaste: Bool?
    var sendsTaste: Bool?
    /// Kanalzug und SQ-Kachel: folgt der Taste „Kanal wählen“.
    var gewaehlt: Bool?

    var kanal: SQKanal { SQKanal(art: art, nummer: min(max(nummer, 1), art.anzahl), aux: art.hatSends ? aux : 0) }
    /// Der zweite Kanal, wenn er zur Art passt.
    var paar: Int? { zweiter.flatMap { art != .lr && $0 != nummer && (1...art.anzahl).contains($0) ? $0 : nil } }
}

extension SQRegler {
    /// Die gezeigten Mix- und Layer-Tasten; `belegt` sind die FX-Plätze mit einem Effekt.
    func ansichtTasten(belegt: [Int]) -> [SQAnsichtTaste] {
        if let ansichten { return ansichten }
        let mixe = (lr ? [0] : []) + (0..<min(max(mon, 0), 12)).map { $0 + 1 } + (0..<min(max(fx, 0), 4)).map { $0 + 13 }
        return mixe.map { .init(art: .mix, nummer: $0) }
            + (0..<min(max(ebenen, 0), 6)).map { .init(art: .layer, nummer: $0) }
            + (geraete ?? belegt).filter { (0..<8).contains($0) }.map { .init(art: .geraet, nummer: $0) }
    }

    /// Fehlende Angaben (ältere Fassung) bekommen die Vorgaben.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        art = try c.decodeIfPresent(SQArt.self, forKey: .art) ?? .input
        nummer = try c.decodeIfPresent(Int.self, forKey: .nummer) ?? 1
        aux = try c.decodeIfPresent(Int.self, forKey: .aux) ?? 0
        meter = try c.decodeIfPresent(Bool.self, forKey: .meter) ?? true
        mute = try c.decodeIfPresent(Bool.self, forKey: .mute) ?? true
        gesperrt = try c.decodeIfPresent(Bool.self, forKey: .gesperrt) ?? false
        eq = try c.decodeIfPresent(Bool.self, forKey: .eq) ?? true
        gain = try c.decodeIfPresent(Bool.self, forKey: .gain) ?? true
        pan = try c.decodeIfPresent(Bool.self, forKey: .pan) ?? true
        bereiche = try c.decodeIfPresent([SQBereich].self, forKey: .bereiche) ?? SQRegler().bereiche
        plaetze = try c.decodeIfPresent([SQPlatz].self, forKey: .plaetze)
        zweiter = try c.decodeIfPresent(Int.self, forKey: .zweiter)
        tippen = try c.decodeIfPresent(SQGeste.self, forKey: .tippen)
        doppelt = try c.decodeIfPresent(SQGeste.self, forKey: .doppelt)
        halten = try c.decodeIfPresent(SQGeste.self, forKey: .halten)
        mon = try c.decodeIfPresent(Int.self, forKey: .mon) ?? 4
        fx = try c.decodeIfPresent(Int.self, forKey: .fx) ?? 4
        namen = try c.decodeIfPresent(Bool.self, forKey: .namen) ?? true
        proZeile = try c.decodeIfPresent(Int.self, forKey: .proZeile) ?? 6
        geraete = try c.decodeIfPresent([Int].self, forKey: .geraete)
        lr = try c.decodeIfPresent(Bool.self, forKey: .lr) ?? true
        ebenen = try c.decodeIfPresent(Int.self, forKey: .ebenen) ?? 6
        ansichten = try c.decodeIfPresent([SQAnsichtTaste].self, forKey: .ansichten)
        pultSchalten = try c.decodeIfPresent(Bool.self, forKey: .pultSchalten)
        pultFolgen = try c.decodeIfPresent(Bool.self, forKey: .pultFolgen)
        folgtLayer = try c.decodeIfPresent(Bool.self, forKey: .folgtLayer)
        selTaste = try c.decodeIfPresent(Bool.self, forKey: .selTaste)
        sendsTaste = try c.decodeIfPresent(Bool.self, forKey: .sendsTaste)
        gewaehlt = try c.decodeIfPresent(Bool.self, forKey: .gewaehlt)
    }
}

/// Faderweg (0 unten, 1 oben) zu dB und zurück; um 0 dB herum am feinsten, wie am Pult.
enum Faderweg {
    private static let punkte: [(weg: Double, db: Double)] = [
        (0, -90), (0.06, -60), (0.17, -40), (0.25, -30), (0.36, -20), (0.51, -10), (0.63, -5), (0.75, 0), (0.875, 5), (1, 10),
    ]

    static func db(_ weg: Double) -> Double {
        let w = min(max(weg, 0), 1)
        guard w > 0.01 else { return -.infinity }
        let i = punkte.firstIndex { $0.weg >= w }!
        let a = punkte[max(i - 1, 0)], b = punkte[max(i, 1)]
        return a.db + (w - a.weg) / (b.weg - a.weg) * (b.db - a.db)
    }

    static func weg(_ db: Double) -> Double {
        if db <= -90 { return 0 }
        if db >= 10 { return 1 }
        let i = punkte.firstIndex { $0.db >= db }!
        let a = punkte[max(i - 1, 0)], b = punkte[max(i, 1)]
        return a.weg + (db - a.db) / (b.db - a.db) * (b.weg - a.weg)
    }
}


/// Ein Abschnitt der Meterbridge: ein Layer vom Pult, eine eigene Auswahl oder ein Kanalbereich.
struct SQBereich: Codable, Equatable {
    var ebene: Int?
    var art: SQArt = .input
    var von = 1
    var bis = 12
    /// Einzeln gewählte Kanäle; bleibt beim Wechsel auf einen Layer erhalten.
    var wahl: [SQPlatz]?

    @MainActor func kanaele(_ sq: SQ) -> [SQKanal] {
        if let ebene { return sq.layer(ebene) }
        if let wahl { return wahl.compactMap(\.kanal) }
        let erste = min(max(von, 1), art.anzahl)
        return (erste...min(max(bis, erste), art.anzahl)).map { SQKanal(art: art, nummer: $0) }
    }
}

extension Layout {
    /// Ältere Layouts hatten statt des Bausteins nur den Schalter „tasten“.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        format = try c.decodeIfPresent(String.self, forKey: .format)
        ohnePult = try c.decodeIfPresent(String.self, forKey: .ohnePult)
        bausteine = try c.decodeIfPresent([Baustein].self, forKey: .bausteine) ?? []
        weitere = try c.decodeIfPresent([Seite].self, forKey: .weitere)
        gemeinsam = try c.decodeIfPresent([Baustein].self, forKey: .gemeinsam)
        // Unter demselben Namen stand früher ein Schalter.
        tasten = (try? c.decodeIfPresent([Tastenfeld].self, forKey: .tasten)).flatMap { $0.isEmpty ? nil : $0 }
        let alt = try decoder.container(keyedBy: Frueher.self)
        if (try? alt.decodeIfPresent(Bool.self, forKey: .tasten)) == true, !bausteine.contains(where: { $0.kachel.typ == .tasten }) {
            bausteine.append(Raster.tastenfeld())
        }
    }

    private enum Frueher: String, CodingKey { case tasten }
}
