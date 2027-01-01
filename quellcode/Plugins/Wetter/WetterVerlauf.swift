import SwiftUI
import TouchDeckKit

/// Eine Spalte im Tagesverlauf: eine oder mehrere Stunden ab `zeit`.
struct Abschnitt: Equatable, Identifiable {
    var zeit: Date
    var symbol: String?
    var temperatur: Double?
    /// Anteil des Abschnitts mit Sonnenschein, 0 bis 1.
    var sonne: Double?
    var regenrisiko: Double?
    /// Niederschlag in mm.
    var niederschlag: Double?
    var wind: Double?
    var boeen: Double?
    var flug: Flug?
    var id: Date { zeit }

    /// Symbol des Abschnitts. Bright Sky meldet auch mit Sonnenschein oft nur „bewölkt“;
    /// ab einer Viertelstunde Sonne je Stunde zeigt es deshalb eine Sonne, wie die Tagesspalte.
    var lage: Wetterlage? {
        let l = Wetterlage.jetzt(symbol)?.lage
        return (sonne ?? 0) >= 0.25 ? l?.mitSonne(wolken: nil) : l
    }

    /// Fasst die Stunden eines Tages zu Spalten von `schritt` Stunden zusammen.
    /// Bright Sky gibt Sonne, Regen und Böen für die Stunde *vor* dem Zeitstempel an; hier stehen sie bei ihrem Beginn.
    static func bilden(aus stunden: [Wetterstunde], tag: Date, schritt: Int, grenzen: Fluggrenzen,
                       kalender: Calendar = .current) -> [Abschnitt] {
        let jeZeit = Dictionary(stunden.map { ($0.zeit, $0) }, uniquingKeysWith: { a, _ in a })
        let eigene = stunden.filter { kalender.isDate($0.zeit, inSameDayAs: tag) }.sorted { $0.zeit < $1.zeit }
        return stride(from: 0, to: eigene.count, by: max(schritt, 1)).map { i in
            let teil = Array(eigene[i..<min(i + max(schritt, 1), eigene.count)])
            let danach = teil.compactMap { jeZeit[$0.zeit + 3600] }
            let sonne = danach.compactMap(\.sonne), mm = danach.compactMap(\.niederschlag)
            var a = Abschnitt(zeit: teil[0].zeit, symbol: teil[teil.count / 2].symbol, temperatur: teil[0].temperatur)
            a.sonne = sonne.isEmpty ? nil : min(sonne.reduce(0, +) / Double(sonne.count * 60), 1)
            a.niederschlag = mm.isEmpty ? nil : mm.reduce(0, +)
            a.regenrisiko = danach.compactMap(\.regenrisiko).max()
            a.wind = teil.compactMap(\.wind).max()
            a.boeen = danach.compactMap(\.boeen).max()
            a.flug = grenzen.bewerten(Wetterstunde(zeit: a.zeit, temperatur: teil.compactMap(\.temperatur).min(),
                                                   wind: a.wind, boeen: a.boeen, regenrisiko: a.regenrisiko))
            return a
        }
    }
}

/// Stunde für Stunde: Lage, Temperatur, Sonne, Regen, Wind und Böen eines Tages.
struct Tagesverlauf: View {
    @Environment(\.u) private var u
    @Environment(\.fluggrenzen) private var grenzen
    @Environment(\.drohnenwetter) private var drohne
    var stunden: [Wetterstunde]
    var tag: Date
    var jetzt: Date

    var body: some View {
        GeometryReader { g in
            let platz = g.size.width - 8 * u
            // Unter 4 u je Spalte wird es unlesbar; dann gelten die Spalten für zwei oder drei Stunden.
            let schritt = platz / 24 >= 4 * u ? 1 : platz / 12 >= 4 * u ? 2 : 3
            let liste = Abschnitt.bilden(aus: stunden, tag: tag, schritt: schritt, grenzen: grenzen)
            let temperaturen = liste.compactMap(\.temperatur)
            let von = temperaturen.min() ?? 0, bis = temperaturen.max() ?? 0
            // Zeilen wachsen mit der Höhe, die Schrift nur, soweit auch die Spalten breit genug sind.
            let hoch = max(g.size.height / (17 * u), 0.8)
            let gross = max(min(hoch, platz / CGFloat(max(liste.count, 1)) / (3.5 * u), 1.6), 1)
            HStack(alignment: .top, spacing: 0) {
                beschriftung(hoch: hoch, gross * u).frame(width: 8 * u)
                ForEach(liste) { a in
                    let dauer = Double(schritt) * 3600
                    spalte(a, lage: bis > von ? ((a.temperatur ?? von) - von) / (bis - von) : 0.5, hoch: hoch, gross * u)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: u)
                            .fill(.white.opacity(a.zeit <= jetzt && jetzt < a.zeit + dauer ? 0.12 : 0)))
                        .opacity(a.zeit + dauer <= jetzt ? 0.4 : 1)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    // Beschriftung und Spalten teilen sich dieselben Zeilenhöhen, in `u`.
    private func zeile(_ hoehe: CGFloat, @ViewBuilder _ inhalt: () -> some View) -> some View {
        inhalt().lineLimit(1).minimumScaleFactor(0.5).frame(height: hoehe)
    }

    /// `h`: Höhe einer Einheit der Zeilen, `s`: Schriftmaß.
    private func beschriftung(hoch: CGFloat, _ s: CGFloat) -> some View {
        let h = hoch * u
        return VStack(alignment: .leading, spacing: 0) {
            zeile(1.9 * h) { Text("Uhr") }
            zeile(3 * h) { Color.clear }
            zeile(3.4 * h) { Label("°C", systemImage: "thermometer.medium") }
            zeile(1.8 * h) { Label("Sonne", systemImage: "sun.max.fill").foregroundStyle(Theme.gold) }
            zeile(3 * h) { Label("Regen", systemImage: "drop.fill").foregroundStyle(Theme.blau) }
            zeile(1.9 * h) { Label("km/h", systemImage: "wind") }
            zeile(1.6 * h) { Text("Böen") }
        }
        .labelStyle(Kurzschild())
        .schrift(s, 1.5)
        .foregroundStyle(Theme.gedimmt)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `lage`: Temperatur zwischen kältester (0) und wärmster Stunde (1); die Zahlen bilden so eine Kurve.
    private func spalte(_ a: Abschnitt, lage: Double, hoch: CGFloat, _ s: CGFloat) -> some View {
        let h = hoch * u
        return VStack(spacing: 0) {
            zeile(1.9 * h) {
                Text("\(Calendar.current.component(.hour, from: a.zeit))").schrift(s, 1.6).foregroundStyle(Theme.gedimmt)
            }
            zeile(3 * h) {
                if let lage = a.lage {
                    let seite = min(2.9 * h, 3 * s)
                    Wettersymbol(lage: lage).frame(width: seite, height: seite)
                }
            }
            zeile(3.4 * h) {
                Text(a.temperatur.map { "\(Int($0.rounded()))°" } ?? "–").schrift(s, 2, .bold)
                    .offset(y: (0.5 - lage) * max(3.4 * h - 2.4 * s, 0))
            }
            zeile(1.8 * h) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    GeometryReader { g in
                        Capsule().fill(Theme.gold).frame(width: g.size.width * (a.sonne ?? 0))
                    }
                }
                .frame(height: min(0.9 * h, 1.3 * u))
                .padding(.horizontal, 0.4 * u)
            }
            zeile(3 * h) {
                let risiko = a.regenrisiko ?? 0, mm = a.niederschlag ?? 0
                VStack(spacing: 0) {
                    Text(a.regenrisiko.map { "\(Int($0.rounded()))%" } ?? " ").schrift(s, 1.5)
                    Text(mm >= 0.1 ? mm.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) + " mm" : " ")
                        .schrift(s, 1.2)
                }
                .foregroundStyle(Theme.blau.opacity(mm >= 0.1 || risiko >= grenzen.regenGelb ? 1 : 0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 0.5 * u)
                    .fill(Theme.blau.opacity(max(risiko / 100 * 0.35, mm >= 0.1 ? 0.2 : 0)))
                    .padding(.horizontal, 0.2 * u))
            }
            zeile(1.9 * h) {
                Text(zahl(a.wind)).schrift(s, 1.7, .bold)
                    .foregroundStyle(warnfarbe(a.wind, grenzen.windGelb, grenzen.windRot) ?? Theme.text)
            }
            zeile(1.6 * h) {
                Text(zahl(a.boeen)).schrift(s, 1.4)
                    .foregroundStyle(warnfarbe(a.boeen, grenzen.boeenGelb, grenzen.boeenRot) ?? Theme.gedimmt)
            }
            if drohne {
                let farbe = switch a.flug {
                case .ok: Theme.gruen
                case .bedingt: Theme.orange
                case .nein: Theme.rot
                case nil: Theme.gedimmt
                }
                Capsule().fill(farbe.opacity(0.8)).frame(height: 0.5 * h).padding(.horizontal, 0.3 * u)
            }
        }
    }

    private func warnfarbe(_ wert: Double?, _ gelb: Double, _ rot: Double) -> Color? {
        guard let wert, wert >= gelb else { return nil }
        return wert >= rot ? Theme.rot : Theme.orange
    }

    private func zahl(_ wert: Double?) -> String {
        wert.map { "\(Int($0.rounded()))" } ?? "–"
    }
}

private struct Kurzschild: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}
