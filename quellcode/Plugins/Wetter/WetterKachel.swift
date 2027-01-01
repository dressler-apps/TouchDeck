import SwiftUI
import TouchDeckKit

struct WetterKachel: View {
    /// Ohne alles, was nur Drohnenflug und Fotografie betrifft.
    var allgemein = false
    @Environment(\.u) private var u
    private let wetter = Wetterdienst.aktuell
    @Environment(\.fluggrenzen) private var grenzen
    @Environment(\.wettertage) private var anzahl
    @Environment(\.drohnenwetter) private var drohnenmodul
    private var drohne: Bool { drohnenmodul && !allgemein }
    /// Angetippter Tag; ohne Auswahl gilt heute.
    @State private var gewaehlt: Date?
    /// Radar der nächsten zwei Stunden.
    @State private var regen: [Regenwert] = []

    var body: some View {
        Glas(waagerecht: 2, senkrecht: 1.6) {
            GeometryReader { g in
                // Alles wächst und schrumpft mit dem Baustein; wird er schmal, fallen Teile weg statt abgeschnitten zu werden.
                let ku = u * min(max(min(g.size.width / (110 * u), g.size.height / (45 * u)), 0.6), 1.3)
                TimelineView(.everyMinute) { t in
                    // Der Stundenverlauf erscheint nur, wenn er neben Kopf und Tagen noch Platz hat.
                    let radar = regen.filter { $0.zeit > t.date - 300 }
                    let verlauf = g.size.height / ku >= 40 && g.size.width / ku >= 60 && !wetter.stunden.isEmpty
                    let tag = gewaehlt.map { max($0, Calendar.current.startOfDay(for: t.date)) }
                        ?? Calendar.current.startOfDay(for: t.date)
                    // Die Tage bleiben flach; was die Kachel an Höhe mehr hat, bekommt vor allem der Stundenverlauf.
                    let rest = g.size.height / ku - 12.4
                    let tageshoehe = min(max(rest - 17, 0), 15.6 + max(rest - 32.6, 0) * 0.25, 21)
                    VStack(spacing: 1.2 * ku) {
                        // Regen steht nur da, wenn in den nächsten zwei Stunden welcher kommt.
                        kopf(t.date, breite: g.size.width / ku, regen: radar.contains { $0.staerke > 0 } ? radar : [], ku)
                        tage(t.date, breite: g.size.width / ku, markiert: verlauf ? tag : nil, ku)
                            .frame(height: verlauf ? tageshoehe * ku : nil)
                        if verlauf {
                            Tagesverlauf(stunden: wetter.stunden, tag: tag, jetzt: t.date)
                        }
                    }
                }
                .environment(\.u, ku)
                .transformEnvironment(\.drohnenwetter) { $0 = $0 && !allgemein }
            }
        }
        .task(id: wetter.ort) {
            regen = []
            guard let ort = wetter.ort else { return }
            while !Task.isCancelled {
                let neu = await Regenwert.abrufen(ort)
                if let neu { regen = neu }
                try? await Task.sleep(for: .seconds(neu == nil ? 60 : 300))
            }
        }
        // Eine Weile nach dem Antippen zeigt die Kachel wieder heute.
        .task(id: gewaehlt) {
            guard gewaehlt != nil else { return }
            try? await Task.sleep(for: .seconds(120))
            if !Task.isCancelled { gewaehlt = nil }
        }
    }

    /// `breite`: verfügbare Breite in `u`.
    private func kopf(_ zeit: Date, breite: CGFloat, regen: [Regenwert], _ u: CGFloat) -> some View {
        let j = wetter.jetzt
        let lage = Wetterlage.jetzt(j?.symbol)
        let zeile1 = [lage?.text, j?.wolken.map { "Wolken \(Int($0.rounded())) %" }].compactMap { $0 }.joined(separator: " · ")
        let zeile2 = "Wind \(zahl(j?.wind)) km/h · Böen \(zahl(j?.boeen))"
        // Der Tagesverlauf bekommt, was neben den aktuellen Werten übrig ist.
        let verlauf = min(66, breite - 62)
        return HStack(spacing: 2 * u) {
            if let lage, breite >= 40 {
                Wettersymbol(lage: lage.lage).frame(width: 10 * u, height: 10 * u)
            }
            Text(j?.temperatur.map { "\(Int($0.rounded()))°" } ?? "–").schrift(u, 8, .bold)
            // Der Regen kommt als dritte Zeile neben die Temperatur; so kostet er keine Höhe.
            VStack(alignment: .leading, spacing: 0.4 * u) {
                Text(j == nil ? (wetter.ohneOrt ? "Ort in den\nEinstellungen wählen" : "Wetter\nnicht verbunden") : zeile1 + "\n" + zeile2)
                    .schrift(u, 2.1).foregroundStyle(Theme.gedimmt).lineSpacing(0.4 * u)
                    .lineLimit(2).minimumScaleFactor(0.6)
                if !regen.isEmpty {
                    HStack(spacing: 0.8 * u) {
                        Image(systemName: "cloud.rain.fill").schrift(u, 1.9)
                        Text(Regenwert.satz(regen)).schrift(u, 2.1, .bold).lineLimit(1).fixedSize()
                        Regenbalken(werte: regen).frame(width: 14 * u, height: 2.4 * u)
                    }
                    .foregroundStyle(Theme.blau)
                }
            }
            Spacer(minLength: 0)
            if let ort = wetter.ort, verlauf >= 40 {
                Lichtverlauf(ort: ort, zeit: zeit, kp: wetter.kp, kpGrenze: grenzen.kpGelb, drohne: drohne, gold: !allgemein)
                    .frame(width: verlauf * u, height: 10 * u)
            }
        }
        .frame(height: 10 * u)
    }

    private func tage(_ zeit: Date, breite: CGFloat, markiert: Date?, _ u: CGFloat) -> some View {
        let liste = wetter.ort.map {
            Wettertag.bilden(aus: wetter.stunden, jetzt: zeit, anzahl: anzahl, grenzen: grenzen, kp: wetter.kp,
                             breite: $0.breite, laenge: $0.laenge)
        } ?? []
        return HStack(spacing: u) {
            if liste.isEmpty {
                Text("keine Vorhersage").schrift(u, 2).foregroundStyle(Theme.gedimmt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(liste.prefix(max(Int(breite / 17), 1))) { tag in
                Tagesspalte(tag: tag, heute: Calendar.current.isDate(tag.datum, inSameDayAs: zeit),
                            kompakt: markiert != nil, markiert: tag.datum == markiert)
                    .contentShape(Rectangle())
                    .onTapGesture { gewaehlt = tag.datum }
            }
        }
    }

    private func zahl(_ wert: Double?) -> String {
        wert.map { "\(Int($0.rounded()))" } ?? "–"
    }
}

private struct Tagesspalte: View {
    @Environment(\.u) private var u
    var tag: Wettertag
    var heute: Bool
    /// Niedriger, weil darunter der Stundenverlauf steht.
    var kompakt = false
    var markiert = false
    @Environment(\.drohnenwetter) private var drohne

    var body: some View {
        let form = RoundedRectangle(cornerRadius: 1.8 * u)
        let farbe = switch tag.flug {
        case .ok: Theme.gruen
        case .bedingt: Theme.orange
        case .nein: Theme.rot
        case nil: Theme.gedimmt
        }
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            (Text(heute ? "Heute " : wochentag + " ")
             + Text(datum).fontWeight(.regular).foregroundStyle(Theme.gedimmt)).schrift(u, 2, .bold)
            Spacer(minLength: 0)
            let symbol = kompakt ? AnyLayout(HStackLayout(spacing: u)) : AnyLayout(VStackLayout(spacing: u))
            symbol {
                Wettersymbol(lage: tag.lage).frame(width: (kompakt ? 5 : 7) * u, height: (kompakt ? 5 : 7) * u)
                (Text("\(tag.hoch.map(String.init) ?? "–")° ")
                 + Text("\(tag.tief.map(String.init) ?? "–")°").foregroundStyle(Color(hex: 0x7F93B3))).schrift(u, 2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 1.4 * u) {
                HStack(spacing: 0.4 * u) {
                    Image(systemName: "sun.max.fill")
                    Text(sonnenstunden)
                }
                .foregroundStyle(Theme.gold)
                HStack(spacing: 0.4 * u) {
                    Image(systemName: "drop.fill")
                    Text(tag.regen.map { "\($0)%" } ?? "–")
                }
                .foregroundStyle(Theme.blau)
            }
            .schrift(u, 2)
            Spacer(minLength: 0)
            HStack(spacing: 0.4 * u) {
                Image(systemName: "wind")
                Text(tag.wind.map { "\($0.lowerBound)–\($0.upperBound) km/h" } ?? "–")
            }
            .schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
            Spacer(minLength: 0)
            if drohne {
                Text(tag.flug?.text ?? "dunkel")
                    .schrift(u, 1.7)
                    .foregroundStyle(farbe)
                    .padding(.horizontal, 1.2 * u)
                    .padding(.vertical, 0.2 * u)
                    .background(Capsule().fill(farbe.opacity(0.1)))
                    .overlay(Capsule().strokeBorder(farbe.opacity(0.53), lineWidth: 1))
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(form.fill(.white.opacity(markiert ? 0.17 : 0.04)))
        .overlay(form.strokeBorder(Theme.gold.opacity(drohne && tag.umrandet ? 1 : 0), lineWidth: 2))
        .overlay(alignment: .bottom) {
            if markiert { Capsule().fill(.white).frame(height: 0.5 * u).padding(.horizontal, 3 * u) }
        }
    }

    private var sonnenstunden: String {
        tag.sonne.map { $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE"))) + " h" } ?? "–"
    }

    private var datum: String {
        tag.datum.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(Locale(identifier: "de_DE")))
    }

    private var wochentag: String {
        tag.datum.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_DE")))
            .replacingOccurrences(of: ".", with: "")
    }
}

/// Tagesverlauf von 0 bis 24 Uhr mit goldener und blauer Stunde, darunter Mond und Kp-Wert.
private struct Lichtverlauf: View {
    @Environment(\.u) private var u
    var ort: Wetterdienst.Ort
    var zeit: Date
    var kp: Double?
    var kpGrenze: Double
    var drohne: Bool
    var gold: Bool

    var body: some View {
        let groesse = 1.7 * u
        let lauf = Himmel.tageslauf(zeit, breite: ort.breite, laenge: ort.laenge)
        let mond = Himmel.mondname(Himmel.mondphase(zeit))
        let gps = kp.map { "Kp \($0.formatted(.number.precision(.fractionLength(0)))) (GPS \($0 >= kpGrenze ? "gestört" : "ruhig"))" }
            ?? "Kp –"
        // Die laufende oder nächste goldene Stunde.
        let naechste = gold ? lauf.goldeneStunden.first { $0 + 3600 > zeit } ?? lauf.goldeneStunden.last : nil
        Canvas { ctx, g in
            let h = g.height / 90
            func x(_ minute: Double) -> Double { g.width * minute / 1440 }
            func x(_ datum: Date) -> Double { x(datum.timeIntervalSince(lauf.beginn) / 60) }
            for a in lauf.abschnitte {
                let farbe = switch a.licht {
                case .nacht: Color(hex: 0x111A33)
                case .blau: Color(hex: 0x2F5BD8)
                case .gold: Color(hex: gold ? 0xFFB340 : 0x8FD0FF)
                case .tag: Color(hex: 0x8FD0FF)
                }
                ctx.fill(Path(CGRect(x: x(Double(a.von)), y: 22 * h, width: x(Double(a.bis - a.von)), height: 14 * h)),
                         with: .color(farbe))
            }
            ctx.fill(Path(CGRect(x: x(zeit) - 1, y: 12 * h, width: 2, height: 42 * h)), with: .color(.white))

            func text(_ s: String, _ mitte: Double, _ y: Double, _ farbe: Color, _ gewicht: Font.Weight = .bold) {
                let t = ctx.resolve(Text(s).font(.system(size: groesse, weight: gewicht)).foregroundStyle(farbe))
                let halb = t.measure(in: g).width / 2
                ctx.draw(t, at: CGPoint(x: min(max(mitte, halb), g.width - halb), y: y * h))
            }
            let uhr = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
                .locale(Locale(identifier: "de_DE"))
            if let a = lauf.aufgang { text("↑ \(a.formatted(uhr))", x(a), 57, .white) }
            if let u = lauf.untergang { text("↓ \(u.formatted(uhr))", x(u), 57, .white) }
            if let naechste { text("Goldene Stunde \(naechste.formatted(uhr))", x(naechste), 9, Theme.gold) }
            text("\(mond.symbol) \(mond.name)" + (drohne ? " · \(gps)" : ""), g.width / 2, 80, Theme.einheit, .regular)
        }
    }
}
