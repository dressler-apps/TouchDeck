import AppKit
import EventKit
import Observation
import SwiftUI
import TouchDeckKit

struct KalenderInfo: Identifiable, Equatable {
    var id: String
    var name: String
    var konto: String
    var farbe: Color
}

struct Termin: Identifiable, Equatable {
    var id: String
    var titel: String
    var von: Date
    var bis: Date
    var ganztags: Bool
    var farbe: Color
    var ort: String?
    var besprechung: URL?
}

/// Liest die Kalender, die in der macOS-App „Kalender“ eingerichtet sind.
@MainActor @Observable
final class Kalender {
    static let aktuell = Kalender()

    enum Zugriff { case offen, erlaubt, verweigert }

    private(set) var zugriff = Zugriff.offen
    private(set) var kalender: [KalenderInfo] = []
    /// Ändert sich, wenn sich am Kalender etwas ändert; die Kacheln lesen dann neu.
    private(set) var stand = 0

    @ObservationIgnored private let speicher = EKEventStore()
    @ObservationIgnored private var gefragt = false

    func starten() {
        guard !gefragt else { return }
        gefragt = true
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: speicher, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lesen() }
        }
        Task {
            let ja = (try? await speicher.requestFullAccessToEvents()) ?? false
            zugriff = ja ? .erlaubt : .verweigert
            if ja { lesen() }
        }
    }

    private func lesen() {
        kalender = speicher.calendars(for: .event)
            .map { KalenderInfo(id: $0.calendarIdentifier, name: $0.title, konto: $0.source.title, farbe: Color(nsColor: $0.color)) }
            .sorted { ($0.konto, $0.name) < ($1.konto, $1.name) }
        stand += 1
    }

    /// Gewählte Kalender einer Kachel; ohne Angabe alle.
    nonisolated static func wahl(_ daten: KachelDaten) -> [String]? {
        daten.werte["kalender"].map { $0.split(separator: "\n").map(String.init) }
    }

    /// Termine im Zeitraum aus den gewählten Kalendern (`nil`: aus allen), ganztägige zuerst.
    func termine(_ von: Date, _ bis: Date, aus gewaehlt: [String]?) -> [Termin] {
        _ = stand
        guard zugriff == .erlaubt else { return [] }
        let quellen = speicher.calendars(for: .event).filter { gewaehlt?.contains($0.calendarIdentifier) ?? true }
        // Eine leere Liste hieße bei EventKit „alle“.
        guard !quellen.isEmpty else { return [] }
        return speicher.events(matching: speicher.predicateForEvents(withStart: von, end: bis, calendars: quellen))
            .map { e in
                Termin(id: "\(e.eventIdentifier ?? e.title ?? "")-\(e.startDate.timeIntervalSince1970)", titel: e.title ?? "",
                       von: e.startDate, bis: e.endDate, ganztags: e.isAllDay, farbe: Color(nsColor: e.calendar.color),
                       ort: e.location?.isEmpty == false ? e.location : nil,
                       besprechung: Self.besprechung([e.url?.absoluteString, e.location, e.notes]))
            }
            .sorted { ($0.ganztags ? 0 : 1, $0.von) < ($1.ganztags ? 0 : 1, $1.von) }
    }

    /// Der Link zum Beitreten aus Adresse, Ort oder Notizen.
    nonisolated static func besprechung(_ texte: [String?]) -> URL? {
        let muster = /https:\/\/(teams\.microsoft\.com\/(l\/meetup-join|meet)\/|teams\.live\.com\/meet\/|[a-z0-9.-]*zoom\.us\/j\/|meet\.google\.com\/|[a-z0-9.-]+\.webex\.com\/)[^\s<>"]*/
        for text in texte {
            if let treffer = text?.firstMatch(of: muster) { return URL(string: String(treffer.0)) }
        }
        return nil
    }
}

/// Ein Monat als Wochenzeilen mit Kalenderwoche (Montag zuerst, ISO).
enum Monatsblatt {
    static var kalender: Calendar {
        var k = Calendar(identifier: .iso8601)
        k.locale = Locale(identifier: "de_DE")
        k.timeZone = .current
        return k
    }

    static func wochen(_ tag: Date) -> [(kw: Int, tage: [Date?])] {
        let k = kalender
        guard let monat = k.dateInterval(of: .month, for: tag), var montag = k.dateInterval(of: .weekOfYear, for: monat.start)?.start else { return [] }
        var zeilen: [(Int, [Date?])] = []
        while montag < monat.end {
            let tage = (0..<7).map { i -> Date? in
                let d = k.date(byAdding: .day, value: i, to: montag)!
                return monat.start <= d && d < monat.end ? d : nil
            }
            zeilen.append((k.component(.weekOfYear, from: montag), tage))
            montag = k.date(byAdding: .day, value: 7, to: montag)!
        }
        return zeilen
    }
}

struct KalenderKachel: View {
    @Environment(\.u) private var u
    private let quelle = Kalender.aktuell
    var daten: KachelDaten
    private var gewaehlt: [String]? { Kalender.wahl(daten) }
    @State private var versatz = 0

    var body: some View {
        TimelineView(.everyMinute) { t in
            let k = Monatsblatt.kalender
            let monat = k.date(byAdding: .month, value: versatz, to: t.date)!
            let wochen = Monatsblatt.wochen(monat)
            let raum = k.dateInterval(of: .month, for: monat)!
            // Tage mit Terminen bekommen einen Punkt.
            let belegt = Set(quelle.termine(raum.start, raum.end, aus: gewaehlt).map { k.startOfDay(for: $0.von) })
            Glas {
                GeometryReader { g in
                    let zeile = g.size.height / 8, schrift = min(zeile * 0.56, g.size.width / 8 * 0.52) / u
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Text(monat.formatted(.dateTime.month(.wide).year(versatz == 0 ? .omitted : .defaultDigits).locale(k.locale!)).uppercased())
                                .schrift(u, schrift, .heavy).foregroundStyle(Theme.cyan)
                                .lineLimit(1).minimumScaleFactor(0.6)
                                .onTapGesture { versatz = 0 }
                            Spacer(minLength: 0)
                            ForEach([-1, 1], id: \.self) { r in
                                Image(systemName: r < 0 ? "chevron.left" : "chevron.right").schrift(u, schrift, .bold)
                                    .frame(width: zeile, height: zeile).contentShape(Rectangle())
                                    .onTapGesture { versatz += r }
                            }
                        }
                        .frame(height: zeile)
                        reihe(zeile) {
                            zelle(Text("KW").foregroundStyle(Theme.gedimmt.opacity(0.6)))
                            ForEach(Array(["M", "D", "M", "D", "F", "S", "S"].enumerated()), id: \.offset) { i, n in
                                zelle(Text(n).foregroundStyle(i > 4 ? Theme.gedimmt : Theme.text))
                            }
                        }
                        .schrift(u, schrift * 0.85, .bold)
                        ForEach(wochen, id: \.kw) { woche in
                            reihe(zeile) {
                                zelle(Text("\(woche.kw)").foregroundStyle(Theme.cyan.opacity(0.7))).schrift(u, schrift * 0.8)
                                ForEach(0..<7, id: \.self) { i in
                                    if let d = woche.tage[i] {
                                        let heute = k.isDate(d, inSameDayAs: t.date)
                                        zelle(Text("\(k.component(.day, from: d))")
                                            .foregroundStyle(heute ? Color.black : i > 4 ? Theme.gedimmt : Theme.text))
                                            .background { if heute { Circle().fill(Theme.cyan).frame(width: zeile, height: zeile) } }
                                            .overlay(alignment: .bottom) {
                                                if belegt.contains(k.startOfDay(for: d)) && !heute {
                                                    Circle().fill(Theme.orange).frame(width: 0.5 * u, height: 0.5 * u)
                                                }
                                            }
                                    } else {
                                        zelle(Text(" "))
                                    }
                                }
                            }
                            .schrift(u, schrift, .semibold)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .onAppear { quelle.starten() }
    }

    private func reihe(_ hoehe: CGFloat, @ViewBuilder _ inhalt: () -> some View) -> some View {
        HStack(spacing: 0, content: inhalt).frame(height: hoehe)
    }

    private func zelle(_ inhalt: some View) -> some View {
        inhalt.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Die Termine eines Tages aus den gewählten Kalendern, übereinander; zum Blättern.
struct TerminKachel: View {
    @Environment(\.u) private var u
    private let quelle = Kalender.aktuell
    var daten: KachelDaten
    private var gewaehlt: [String]? { Kalender.wahl(daten) }
    /// 0 = heute.
    @State private var versatz = 0

    var body: some View {
        TimelineView(.everyMinute) { t in
            let k = Monatsblatt.kalender
            let tag = k.dateInterval(of: .day, for: k.date(byAdding: .day, value: versatz, to: t.date)!)!
            // Heute ist Vorbeies vorbei; an anderen Tagen steht alles.
            let termine = quelle.termine(tag.start, tag.end, aus: gewaehlt)
                .filter { versatz != 0 || $0.ganztags || $0.bis > t.date }
            Glas {
                VStack(alignment: .leading, spacing: 0.6 * u) {
                    kopf(tag.start)
                    if quelle.zugriff != .erlaubt {
                        hinweis(quelle.zugriff == .offen ? "warte auf Freigabe" : "Freigabe fehlt: Systemeinstellungen → Datenschutz → Kalender")
                    } else if termine.isEmpty {
                        hinweis(versatz == 0 ? "keine Termine mehr" : "keine Termine")
                    } else {
                        ScrollView {
                            VStack(spacing: 0.6 * u) {
                                ForEach(termine) { zeile($0, jetzt: t.date) }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear { quelle.starten() }
    }

    /// Tag mit Pfeilen; Antippen des Namens führt zurück zu heute.
    private func kopf(_ tag: Date) -> some View {
        let datum = tag.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(Locale(identifier: "de_DE")))
        let name = switch versatz {
        case 0: daten.titel ?? "Heute"
        case -1: "Gestern"
        case 1: "Morgen"
        default: datum
        }
        return HStack(spacing: 0) {
            Ueberschrift(text: name)
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentShape(Rectangle())
                .onTapGesture { versatz = 0 }
            if abs(versatz) == 1 {
                Text(datum).schrift(u, 1.5).foregroundStyle(Theme.gedimmt).padding(.leading, u).lineLimit(1)
            }
            Spacer(minLength: 0)
            ForEach([-1, 1], id: \.self) { r in
                Image(systemName: r < 0 ? "chevron.left" : "chevron.right").schrift(u, 2, .bold)
                    .frame(width: 4 * u, height: 3.6 * u).contentShape(Rectangle())
                    .onTapGesture { versatz += r }
            }
        }
    }

    private func hinweis(_ text: String) -> some View {
        Text(text).schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
    }

    private func zeile(_ e: Termin, jetzt: Date) -> some View {
        let laeuft = !e.ganztags && e.von <= jetzt
        return HStack(spacing: 0.8 * u) {
            Capsule().fill(e.farbe).frame(width: 0.6 * u)
            VStack(alignment: .leading, spacing: 0) {
                Text(e.titel).schrift(u, 1.9, .bold)
                Text(e.ganztags ? "ganztägig" : "\(e.von.formatted(date: .omitted, time: .shortened)) – \(e.bis.formatted(date: .omitted, time: .shortened))" + (e.ort.map { " · " + $0 } ?? ""))
                    .schrift(u, 1.5).foregroundStyle(laeuft ? Theme.gruen : Theme.gedimmt)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let url = e.besprechung {
                Image(systemName: "video.fill").schrift(u, 2).foregroundStyle(.white)
                    .frame(width: 5 * u, height: 3.6 * u)
                    .background(Capsule().fill(laeuft ? Theme.gruen.opacity(0.8) : Theme.violett.opacity(0.6)))
                    .onTapGesture { NSWorkspace.shared.open(url) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
