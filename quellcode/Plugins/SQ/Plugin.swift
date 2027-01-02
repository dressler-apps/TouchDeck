import SwiftUI
import TouchDeckKit

@_cdecl("touchDeckSchnittstelle_SQPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_SQPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(SQErweiterung()).toOpaque()
}

/// Zustand, den Kacheln, Tasten und Fenster teilen.
@MainActor
enum SQPult {
    static let sq = SQ()
    static let fenster = SQFenster()
    static let regler = SQReglerFenster()
    static let zuweisung = SQZuweisung()
}

extension View {
    @MainActor func mitPult() -> some View {
        environment(SQPult.sq).environment(SQPult.sq.ansicht).environment(SQPult.fenster)
            .environment(SQPult.regler).environment(SQPult.zuweisung)
    }
}

final class SQErweiterung: TouchDeckPlugin {
    /// Die Adresse steht in der Konfiguration.
    static var adresse: String { Wirt.werte("sq")["adresse"] ?? "" }

    private var an = false
    private var sq: SQ { SQPult.sq }

    override var kennung: String { "sq" }
    override var name: String { "Mischpult Allen & Heath SQ" }
    override var geraetName: String { "Mischpult" }
    override var geraetFehlt: Bool { !sq.verbunden }

    override var kacheln: [KachelArt] {
        func art(_ typ: PultKachel.Typ, _ name: String, _ w: Int, _ h: Int, regler: SQRegler? = nil, farbe: Bool = false,
                 titel: Bool = false, bedienbar: Bool = false) -> KachelArt {
            var a = KachelArt(typ: typ.rawValue, name: name, breite: w, hoehe: h, wischbar: false,
                              farbe: farbe ? "wie am Pult" : nil, werte: regler.map { ["sq": SQText.aus($0)] } ?? [:],
                              titelHinweis: titel ? "Name vom Pult" : nil)
            a.brauchtGeraet = true
            a.ersatz = .beiAusfall("Ohne Mischpult")
            a.bedienbarBeimBearbeiten = bedienbar
            if !titel { a.extras["ohneTitel"] = "1" }
            return a
        }
        return [
            art(.sqBank, "SQ-Faderbank (16 Kanäle)", 24, 13, regler: SQRegler(bereiche: [SQBereich(von: 1, bis: 16)]), farbe: true, bedienbar: true),
            art(.sqKachel, "SQ-Kachel", 4, 5, regler: SQRegler(), farbe: true, titel: true),
            art(.sqFader, "SQ-Kanalzug", 2, 13, regler: SQRegler(), farbe: true, titel: true),
            art(.sqBridge, "SQ-Meterbridge", 18, 7, regler: SQRegler(), farbe: true, bedienbar: true),
            art(.sqAnsicht, "SQ-Mix & Layer", 8, 9, regler: SQRegler()),
            art(.sqFXWahl, "SQ-FX-Wähltasten", 12, 5),
            art(.sqFX, "SQ-FX-Gerät", 18, 9),
            art(.sqSoftKeys, "SQ-SoftKeys", 12, 6),
            art(.sqSzenen, "SQ-Szenen", 12, 6),
            art(.sqPlayer, "SQ-Player", 8, 5),
            art(.sqMehrspur, "SQ-Multitrack", 8, 5),
        ]
    }

    override var freigaben: Set<String> { ["netz"] }
    override var dauerFreigaben: Set<String> { ["netz"] }
    override var netzVerbunden: Bool { sq.verbunden }

    override func eingeschaltet(_ an: Bool) {
        self.an = an
        sq.pruefen(an ? Self.adresse : "")
    }

    /// Verbindet neu, wenn sich die Adresse geändert hat, etwa durch eine Sicherung.
    override func takt(_ typen: Set<String>) { sq.pruefen(an ? Self.adresse : "") }
    override func neuVerbinden() { sq.neuVerbinden() }

    override var hinweis: VerbindungsHinweis? {
        guard an, !sq.verbunden, !Self.adresse.isEmpty else { return nil }
        return VerbindungsHinweis(titel: "Mischpult nicht verbunden", grund: sq.meldung) { SQPult.sq.neuVerbinden() }
    }

    override func nachricht(_ name: String, _ werte: [String: String]) -> [String: String]? {
        switch name {
        case "auswahl":
            SQPult.zuweisung.bank = nil
            SQPult.zuweisung.bruecke = nil
        case "bearbeitenBeginnt":
            SQPult.regler.schliessen(sq)
            SQPult.fenster.schliessen()
        default: return nil
        }
        return [:]
    }

    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView {
        AnyView(SQKachelBild(kachel: PultKachel(typ, daten)).mitPult())
    }

    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(SQKachelWahl(typ: typ, daten: daten).mitPult())
    }

    override func deckUeberlagerung(_ lage: DeckLage) -> AnyView? { AnyView(SQUeberlagerung(lage: lage).mitPult()) }

    // MARK: Anordnungen

    override func vorlagen(hochkant: Bool) -> [PluginVorlage] { [SQVorlagen.mischen(hochkant: hochkant)] }

    override var befehle: [PluginBefehl] { [PluginBefehl(name: "Meterbridge und Kanalzüge …") { SQVorlagen.fragen() }] }

    override func kachelNeu(_ typ: String, _ daten: KachelDaten, vorhandene: [(typ: String, daten: KachelDaten)]) -> KachelDaten {
        // Der nächste noch nicht belegte Eingang.
        var kachel = PultKachel(typ, daten)
        guard kachel.typ == .sqFader else { return daten }
        let belegt = Set(vorhandene.compactMap { PultKachel($0.typ, $0.daten).sq }.filter { $0.art == .input }.map(\.nummer))
        kachel.sq?.nummer = (1...48).first { !belegt.contains($0) } ?? 1
        return kachel.daten
    }

    override func kachelKopie(_ typ: String, _ daten: KachelDaten) -> KachelDaten {
        var kachel = PultKachel(typ, daten)
        guard let s = kachel.sq else { return daten }
        if kachel.typ == .sqFader { kachel.sq?.nummer = min(s.nummer + 1, s.art.anzahl) }
        kachel.titel = nil
        return kachel.daten
    }

    override func kachelUebernehmen(_ typ: String, _ daten: KachelDaten, von vorlage: KachelDaten) -> KachelDaten {
        var kachel = PultKachel(typ, daten)
        guard let v = PultKachel(typ, vorlage).sq else { return daten }
        var s = kachel.sq ?? SQRegler()
        (s.meter, s.mute, s.gesperrt, s.eq, s.gain, s.pan) = (v.meter, v.mute, v.gesperrt, v.eq, v.gain, v.pan)
        (s.tippen, s.doppelt, s.halten, s.aux) = (v.tippen, v.doppelt, v.halten, v.aux)
        (s.mon, s.fx, s.namen, s.proZeile) = (v.mon, v.fx, v.namen, v.proZeile)
        kachel.sq = s
        return kachel.daten
    }

    // MARK: Einstellungen

    override var einstellungenSymbol: String? { "slider.vertical.3" }
    override func einstellungen() -> AnyView { AnyView(SQVerbindung(sq: sq)) }
    override var status: String { sq.meldung }

    // MARK: Tasten

    override var tasten: [TastenArt] {
        var art = TastenArt(typ: "sq", name: "SQ-Mischpult", symbol: "slider.vertical.3")
        art.titelHinweis = "Name vom Pult"
        return [art]
    }

    override func tasteFragen(_ typ: String, alt: TasteDaten?, schritt: Bool) -> TasteDaten? {
        guard !Self.adresse.isEmpty else {
            Wirt.melden("Noch kein Pult eingerichtet. Die Adresse steht unter „Einstellungen“ → „Plugins“.")
            return nil
        }
        var daten = TasteDaten(typ: typ)
        daten.sqTaste = alt?.sqTaste ?? SQTaste()
        return daten
    }

    override func tasteBild(_ typ: String, _ daten: TasteDaten) -> TasteBild { sq.tasteBild(daten) }
    /// SQ-Tasten zeigen Text und Pegel; ein Zeichen haben dort nur die Player-Tasten.
    override func tasteHatZeichen(_ typ: String, _ daten: TasteDaten) -> Bool { daten.sqTaste?.funktion == .usb }
    override func tasteKurz(_ typ: String, _ daten: TasteDaten) -> String { daten.sqTaste?.kurz ?? "?" }
    override func tasteAusfuehren(_ typ: String, _ daten: TasteDaten) async -> Bool { sq.ausfuehren(daten, fenster: SQPult.fenster) }

    override func tasteEinstellungen(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView {
        AnyView(SQTastenWahl(daten: daten).mitPult())
    }

    override func tasteVerhalten(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView? { AnyView(SQTastenVerhalten(daten: daten)) }

    override func tasteBedienung(_ typ: String, _ daten: TasteDaten, ausfuehren: @escaping @MainActor () -> Void) -> TastenBedienung? {
        guard let taste = daten.sqTaste.map(sq.aufgeloest), taste.brauchtGesten else { return nil }
        let bedienung = SQBedienung()
        bedienung.beginnen(taste, sq: sq, fenster: SQPult.regler, funktion: ausfuehren)
        return TastenBedienung(bewegt: { bedienung.bewegt($0, einheit: $1) }, loslassen: { bedienung.loslassen() },
                               abbrechen: { bedienung.abbrechen() }, regelt: { bedienung.regelt })
    }

    override func tasteUebernehmen(_ typ: String, _ daten: TasteDaten, von vorlage: TasteDaten) -> TasteDaten {
        var neu = daten
        if var s = daten.sqTaste, let v = vorlage.sqTaste {
            (s.funktion, s.aux, s.db, s.tippen, s.doppelt, s.halten) = (v.funktion, v.aux, v.db, v.tippen, v.doppelt, v.halten)
            neu.sqTaste = s.passend
        }
        return neu
    }
}

/// Die Kachel zur Art.
struct SQKachelBild: View {
    var kachel: PultKachel

    var body: some View {
        switch kachel.typ {
        case .sqFader: FaderKachel(kachel: kachel)
        case .sqBridge: MeterbridgeKachel(kachel: kachel)
        case .sqAnsicht: AnsichtKachel(kachel: kachel)
        case .sqBank: FaderbankKachel(kachel: kachel)
        case .sqFXWahl: FXWahlKachel(kachel: kachel)
        case .sqFX: FXKachel()
        case .sqKachel: SQKachel(kachel: kachel)
        case .sqSoftKeys: SoftKeyKachel(kachel: kachel)
        case .sqSzenen: SzenenKachel()
        case .sqPlayer: PlayerKachel(multitrack: false)
        case .sqMehrspur: PlayerKachel(multitrack: true)
        default: EmptyView()
        }
    }
}
