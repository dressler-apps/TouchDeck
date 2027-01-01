import Observation
import SwiftUI

/// Was Antippen, Doppeltipp und Halten bei einer SQ-Taste oder SQ-Kachel tun.
enum SQGeste: String, Codable, CaseIterable, Sendable {
    case funktion, mute, nullDB, regler, nichts, sel, sends

    var name: String {
        switch self {
        case .funktion: "Funktion der Taste"
        case .mute: "Mute umschalten"
        case .nullDB: "Auf 0 dB"
        case .regler: "Regler öffnen"
        case .nichts: "Nichts"
        case .sel: "Sel (Kanal wählen)"
        case .sends: "Sends on Fader"
        }
    }
}

extension SQTaste {
    var mitPegel: Bool { funktion.hatKanal && art.hatPegel }
    /// Ohne eigene Wahl: Anzeigen schaltet Mute, Doppeltipp 0 dB, Halten öffnet den Regler.
    var tippenGeste: SQGeste { tippen ?? (funktion == .pegel ? .mute : .funktion) }
    var doppeltGeste: SQGeste { doppelt ?? (funktion == .pegel ? .nullDB : .nichts) }
    var haltenGeste: SQGeste { halten ?? (funktion == .waehlen ? .mute : mitPegel ? .regler : .nichts) }
    var brauchtGesten: Bool { tippenGeste != .funktion || doppeltGeste != .nichts || haltenGeste != .nichts }
}

/// Der große Regler, der beim Halten aufklappt.
@MainActor @Observable
final class SQReglerFenster {
    private(set) var kanal: SQKanal?
    /// Zweiter Kanal eines Stereo-Paars; er bekommt denselben Pegel.
    private(set) var partner: SQKanal?
    private(set) var weg = 0.0
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var gesendet = Date.distantPast

    /// Nur mit bekanntem Pegel; sonst würde blind geschrieben.
    func oeffnen(_ kanaele: [SQKanal], _ sq: SQ) -> Bool {
        guard let k = kanaele.first, let pegel = sq.pegel(k) else { return false }
        kanal = k
        partner = kanaele.dropFirst().first
        start = Faderweg.weg(SQPegel.db(pegel))
        weg = start
        return true
    }

    /// `strecke`: Zugweg für den ganzen Fader. Seitlich weggezogen geht es feiner.
    func ziehen(_ zug: CGSize, strecke: CGFloat, _ sq: SQ) {
        guard let kanal else { return }
        let fein = 1 / (1 + max(0, abs(zug.width) - strecke / 8) / (strecke / 6))
        weg = min(max(start - Double(zug.height / strecke * fein), 0), 1)
        if Date().timeIntervalSince(gesendet) > 0.04 {
            gesendet = Date()
            senden(kanal, sq)
        }
    }

    private func senden(_ k: SQKanal, _ sq: SQ) {
        for ziel in [k] + (partner.map { [$0] } ?? []) { _ = sq.pegelSetzen(ziel, SQPegel.wert(Faderweg.db(weg))) }
    }

    func schliessen(_ sq: SQ) {
        if let kanal, weg != start { senden(kanal, sq) }
        (kanal, partner) = (nil, nil)
    }
}

/// Unterscheidet Antippen, Doppeltipp und Halten. Beim Halten mit Regler wird ohne Absetzen weitergezogen.
@MainActor
final class SQBedienung {
    static let halteZeit = Duration.milliseconds(350)
    static let doppelZeit = Duration.milliseconds(280)

    private struct Ziel {
        var taste: SQTaste
        var sq: SQ
        var fenster: SQReglerFenster
        var funktion: () -> Void
    }

    private var ziel: Ziel?
    private var halten: Task<Void, Never>?
    private var wartend: Task<Void, Never>?
    private(set) var regelt = false
    private var erledigt = false
    private var zug = CGSize.zero
    private var beginn = CGSize.zero

    var gedrueckt: Bool { ziel != nil }

    /// Ohne Folgen beenden, z. B. wenn aus dem Druck ein Verschieben wird.
    func abbrechen() {
        halten?.cancel()
        ziel = nil
    }

    func beginnen(_ taste: SQTaste, sq: SQ, fenster: SQReglerFenster, funktion: @escaping () -> Void) {
        ziel = Ziel(taste: taste, sq: sq, fenster: fenster, funktion: funktion)
        (regelt, erledigt, zug, beginn) = (false, false, .zero, .zero)
        let geste = taste.haltenGeste
        guard geste != .nichts else { return }
        halten = Task {
            try? await Task.sleep(for: Self.halteZeit)
            guard !Task.isCancelled, let z = ziel else { return }
            if geste == .regler {
                beginn = zug
                regelt = z.fenster.oeffnen(z.taste.kanaele, z.sq)
            } else {
                ausfuehren(geste, z)
            }
            erledigt = true
        }
    }

    /// `einheit`: 1 % der Fensterhöhe.
    func bewegt(_ weg: CGSize, einheit: CGFloat) {
        guard let z = ziel else { return }
        zug = weg
        if regelt {
            z.fenster.ziehen(CGSize(width: weg.width - beginn.width, height: weg.height - beginn.height), strecke: 50 * einheit, z.sq)
        } else if hypot(weg.width, weg.height) > 4 * einheit {
            // Weggezogen, bevor gehalten war: nichts auslösen.
            halten?.cancel()
            erledigt = true
        }
    }

    func loslassen() {
        guard let z = ziel else { return }
        ziel = nil
        halten?.cancel()
        if regelt {
            z.fenster.schliessen(z.sq)
        } else if !erledigt {
            getippt(z)
        }
    }

    private func getippt(_ z: Ziel) {
        guard z.taste.doppeltGeste != .nichts else { return ausfuehren(z.taste.tippenGeste, z) }
        if let w = wartend {
            w.cancel()
            wartend = nil
            ausfuehren(z.taste.doppeltGeste, z)
        } else {
            // Kurz warten, ob ein zweiter Tipp folgt.
            wartend = Task {
                try? await Task.sleep(for: Self.doppelZeit)
                guard !Task.isCancelled else { return }
                wartend = nil
                ausfuehren(z.taste.tippenGeste, z)
            }
        }
    }

    private func ausfuehren(_ geste: SQGeste, _ z: Ziel) {
        switch geste {
        case .funktion: z.funktion()
        case .mute: z.sq.muteUmschalten(z.taste.kanaele)
        case .nullDB: for k in z.taste.kanaele { _ = z.sq.pegelSetzen(k, SQPegel.wert(0)) }
        case .sel: z.sq.waehlen(z.taste)
        case .sends: if let mix = SQAnsicht.mix(z.taste.kanal) { z.sq.ansicht.umschalten(mix) }
        case .regler, .nichts: break
        }
    }
}

struct SQGesten: ViewModifier {
    @Environment(\.u) private var u
    @Environment(SQ.self) private var sq
    @Environment(SQReglerFenster.self) private var fenster
    var taste: SQTaste
    var funktion: () -> Void
    @State private var bedienung = SQBedienung()

    func body(content: Content) -> some View {
        content.gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { d in
                if !bedienung.gedrueckt { bedienung.beginnen(taste, sq: sq, fenster: fenster, funktion: funktion) }
                bedienung.bewegt(d.translation, einheit: u)
            }
            .onEnded { _ in bedienung.loslassen() })
    }
}

/// Aufgeklappter Regler mit Pegelanzeige.
struct SQReglerAnzeige: View {
    @Environment(\.u) private var u
    @Environment(SQ.self) private var sq
    var kanal: SQKanal
    var partner: SQKanal?
    var weg: Double

    var body: some View {
        let farbe = SQFarbe.von(sq, kanal.art, kanal.nummer, wahl: nil)
        VStack(spacing: 1.4 * u) {
            Text(partner.map { SQ.paarName(sq.name(kanal.art, kanal.nummer), sq.name($0.art, $0.nummer)) }
                 ?? sq.name(kanal.art, kanal.nummer)).schrift(u, 3, .heavy)
            if kanal.aux > 0 { Text("› " + sq.zielName(kanal.aux)).schrift(u, 2) }
            GeometryReader { g in
                let knopf = 9 * u, strecke = g.size.height - knopf
                ZStack(alignment: .top) {
                    Vertieft(radius: 1, farbe: .black).frame(width: 5 * u)
                    SQPegelAnzeigen(kanaele: [kanal] + (partner.map { [$0] } ?? []), breite: 4 * u)
                        .padding(.vertical, 0.6 * u)
                    Rectangle().fill(.white.opacity(0.6)).frame(width: 12 * u, height: 2)
                        .offset(y: knopf / 2 + strecke * (1 - Faderweg.weg(0)))
                    Faderkappe(farbe: farbe).opacity(0.7)
                        .frame(width: 12 * u, height: knopf)
                        .offset(y: strecke * (1 - weg))
                }
                .frame(maxWidth: .infinity)
                // Links neben dem Regler, damit der Pegel frei bleibt.
                .overlay(alignment: .leading) {
                    AbsenkungsSpalte(kanaele: [kanal] + (partner.map { [$0] } ?? []))
                }
            }
            Text(SQPegel.text(SQPegel.wert(Faderweg.db(weg)))).schrift(u, 5, .heavy)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .padding(2 * u)
        .frame(width: 26 * u)
        .background(Erhaben(radius: 2.4, farbe: Color(hex: 0x232733), hoehe: 2))
        .padding(.vertical, 3 * u)
        .allowsHitTesting(false)
    }
}

/// Ein Kanal in Kachelgröße: Name, Farbe, Pegel, Anzeige; Gesten wie bei den Tasten.
struct SQKachel: View {
    @Environment(\.u) private var u
    @Environment(SQ.self) private var sq
    var kachel: Kachel

    var body: some View {
        let regler = sq.aufgeloest(kachel.sq ?? SQRegler())
        let k = regler.kanal
        let stumm = sq.mute(k) == true
        let taste = SQTaste(funktion: .pegel, art: k.art, nummer: k.nummer, aux: k.aux, zweiter: regler.paar,
                            tippen: regler.tippen, doppelt: regler.doppelt, halten: regler.halten)
        HStack(spacing: u) {
            VStack(spacing: 0.6 * u) {
                Text(kachel.titel ?? (regler.gewaehlt == true ? sq.wahlTitel : nil) ?? sq.name(taste)).schrift(u, 2.2, .bold)
                if k.aux > 0 { Text("› " + sq.zielName(k.aux)).schrift(u, 1.5).foregroundStyle(Theme.gedimmt) }
                Text(sq.pegel(k).map(SQPegel.text) ?? "–").schrift(u, 4, .heavy)
                Text(stumm ? "MUTE" : sq.verbunden ? " " : "nicht verbunden").schrift(u, 1.6, .bold)
                Capsule().fill(SQFarbe.von(sq, k.art, k.nummer, wahl: kachel.farbe)).frame(height: 0.8 * u)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            SQPegelAnzeigen(kanaele: taste.kanaele, breite: 2 * u)
            AbsenkungsSpalte(kanaele: taste.kanaele)
        }
        .padding(1.4 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Erhaben(radius: 2.6, farbe: stumm ? Color(hex: 0x7A1F2E) : Color(hex: 0x262C3F)))
        .contentShape(Rectangle())
        .modifier(SQGesten(taste: taste) {})
    }
}

/// Aufgeklappter Lautstärkeregler für Mac und Spotify.
struct LautstaerkeAnzeige: View {
    @Environment(\.u) private var u
    var farbe: Color
    var name: String
    var wert: Double

    var body: some View {
        VStack(spacing: 1.4 * u) {
            Text(name).schrift(u, 2.6, .heavy)
            GeometryReader { g in
                let knopf = 9 * u, strecke = g.size.height - knopf
                ZStack(alignment: .top) {
                    Vertieft(radius: 1, farbe: .black).frame(width: 5 * u)
                    Capsule().fill(farbe).frame(width: 3 * u, height: strecke * wert + knopf / 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    Faderkappe(farbe: farbe).opacity(0.75)
                        .frame(width: 12 * u, height: knopf)
                        .offset(y: strecke * (1 - wert))
                }
                .frame(maxWidth: .infinity)
            }
            Text("\(Int((wert * 100).rounded())) %").schrift(u, 5, .heavy)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .padding(2 * u)
        .frame(width: 26 * u)
        .background(Erhaben(radius: 2.4, farbe: Color(hex: 0x232733), hoehe: 2))
        .padding(.vertical, 3 * u)
        .allowsHitTesting(false)
    }
}

/// Eine oder, beim Stereo-Paar, zwei Pegelanzeigen nebeneinander.
struct SQPegelAnzeigen: View {
    @Environment(\.u) private var u
    @Environment(SQ.self) private var sq
    var kanaele: [SQKanal]
    var breite: CGFloat

    var body: some View {
        HStack(spacing: 0.3 * u) {
            ForEach(kanaele, id: \.nummer) { k in
                ZStack {
                    Vertieft(radius: 0.4, farbe: .black)
                    Pegel(sq: sq, kanal: SQKanal(art: k.art, nummer: k.nummer), glatt: true).padding(0.2 * u)
                }
                .frame(width: breite)
                .id("\(k.art)-\(k.nummer)")
            }
        }
    }
}
