import AppKit
import SwiftUI
import TouchDeckKit

/// Abfahrten einer Haltestelle von Transitous (https://transitous.org), einem Dienst von Freiwilligen
/// für quelloffene, nicht kommerzielle Programme.
struct Abfahrt: Identifiable, Equatable, Sendable {
    var id: String
    var linie: String
    /// Linienfarbe als RRGGBB.
    var farbe: String?
    var ziel: String
    var zeit: Date
    var plan: Date
    var faelltAus: Bool
    /// Nur bei einem Zielort: Ankunft dort, Umstiege und die Anschlusslinien.
    var ankunft: Date?
    var umstiege = 0
    var weiter: [String] = []

    struct Halt: Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var gebiet: String
    }

    static let quellen = URL(string: "https://transitous.org/sources/")!

    static func lesen(_ antwort: Any?) -> [Abfahrt]? {
        guard let liste = (antwort as? [String: Any])?["stopTimes"] as? [[String: Any]] else { return nil }
        let format = ISO8601DateFormatter()
        return liste.enumerated().compactMap { n, e in
            guard let ort = e["place"] as? [String: Any], let text = ort["departure"] as? String,
                  let zeit = format.date(from: text) else { return nil }
            return Abfahrt(id: "\(n)-\(e["tripId"] as? String ?? "")", linie: e["displayName"] as? String ?? e["routeShortName"] as? String ?? "",
                           farbe: e["routeColor"] as? String, ziel: e["headsign"] as? String ?? "", zeit: zeit,
                           plan: (ort["scheduledDeparture"] as? String).flatMap(format.date) ?? zeit,
                           faelltAus: e["cancelled"] as? Bool == true || e["tripCancelled"] as? Bool == true)
        }
    }

    /// Verbindungen zum Zielort; Wege nur zu Fuß zählen nicht.
    static func verbindungen(_ antwort: Any?) -> [Abfahrt]? {
        guard let liste = (antwort as? [String: Any])?["itineraries"] as? [[String: Any]] else { return nil }
        let format = ISO8601DateFormatter()
        func linie(_ l: [String: Any]) -> String { l["displayName"] as? String ?? l["routeShortName"] as? String ?? "" }
        return liste.enumerated().compactMap { n, e in
            let fahrten = (e["legs"] as? [[String: Any]] ?? []).filter { $0["mode"] as? String != "WALK" }
            guard let erste = fahrten.first, let ort = erste["from"] as? [String: Any],
                  let zeit = (ort["departure"] as? String).flatMap(format.date),
                  let an = (e["endTime"] as? String).flatMap(format.date) else { return nil }
            return Abfahrt(id: "\(n)-\(erste["tripId"] as? String ?? "")", linie: linie(erste), farbe: erste["routeColor"] as? String,
                           ziel: erste["headsign"] as? String ?? "", zeit: zeit,
                           plan: (ort["scheduledDeparture"] as? String).flatMap(format.date) ?? zeit,
                           faelltAus: fahrten.contains { $0["cancelled"] as? Bool == true },
                           ankunft: an, umstiege: (e["transfers"] as? NSNumber)?.intValue ?? fahrten.count - 1,
                           weiter: fahrten.dropFirst().map(linie))
        }
        .sorted { $0.zeit < $1.zeit }
    }

    /// `orte`: auch Adressen und Orte, als Koordinaten; sonst nur Haltestellen.
    static func haltestellen(_ antwort: Any?, orte: Bool = false) -> [Halt] {
        (antwort as? [[String: Any]] ?? []).compactMap { e in
            guard let name = e["name"] as? String else { return nil }
            let kennung: String? = if e["type"] as? String == "STOP" {
                e["id"] as? String
            } else if orte, let lat = e["lat"] as? Double, let lon = e["lon"] as? Double {
                "\(lat),\(lon)"
            } else {
                nil
            }
            guard let id = kennung else { return nil }
            let gebiete = e["areas"] as? [[String: Any]] ?? []
            let gebiet = gebiete.first { $0["default"] as? Bool == true }?["name"] as? String
            return Halt(id: id, name: name, gebiet: gebiet ?? e["country"] as? String ?? "")
        }
    }

    /// Transitous verlangt Name, Version und eine Kontaktadresse.
    private static func holen(_ pfad: String, _ parameter: [String: String]) async -> Any? {
        var teile = URLComponents(string: "https://api.transitous.org/api/" + pfad)!
        teile.queryItems = parameter.map { URLQueryItem(name: $0.key, value: $0.value) }
        var anfrage = URLRequest(url: teile.url!, timeoutInterval: 15)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        anfrage.setValue("TouchDeck/\(version) (https://dressler-apps.github.io/TouchDeck/)", forHTTPHeaderField: "User-Agent")
        guard let (daten, antwort) = try? await URLSession.shared.data(for: anfrage),
              (antwort as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: daten)
    }

    static func abrufen(_ halt: String) async -> [Abfahrt]? {
        lesen(await holen("v5/stoptimes", ["stopId": halt, "n": "20"]))
    }

    static func abrufen(_ halt: String, nach ziel: String) async -> [Abfahrt]? {
        verbindungen(await holen("v5/plan", ["fromPlace": halt, "toPlace": ziel, "numItineraries": "8"]))
    }

    static func suchen(_ text: String, orte: Bool = false) async -> [Halt] {
        var parameter = ["text": text, "language": "de"]
        if !orte { parameter["type"] = "STOP" }
        return haltestellen(await holen("v1/geocode", parameter), orte: orte)
    }
}

struct AbfahrtenKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    private var haltestelle: String? { daten.werte["haltestelle"] }
    private var ziel: String? { daten.werte["ziel"] }
    private var uhrzeit: Bool { daten.werte["uhrzeit"] != nil }
    @State private var liste: [Abfahrt]?
    @State private var fehlt = false

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.6 * u) {
                Ueberschrift(text: (daten.titel ?? "Abfahrten") + (daten.werte["zielName"].map { " → " + $0 } ?? ""))
                if haltestelle == nil {
                    Text("Haltestelle beim Bearbeiten wählen").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                } else if liste == nil {
                    Text(fehlt ? "Fahrplan nicht erreichbar" : "lädt …").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                }
                TimelineView(.periodic(from: .now, by: 10)) { t in
                    GeometryReader { g in
                        let kommende = (liste ?? []).filter { $0.zeit > t.date - 60 }
                        VStack(spacing: 0.4 * u) {
                            ForEach(kommende.prefix(max(Int(g.size.height / (3.6 * u)), 0))) { zeile($0, t.date) }
                        }
                    }
                }
                // Namensnennung, wie Transitous sie verlangt.
                Text("Daten: transitous.org/sources · © OpenStreetMap").schrift(u, 1.1).foregroundStyle(Theme.gedimmt)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .onTapGesture { if !Sperre.aktiv { NSWorkspace.shared.open(Abfahrt.quellen) } }
            }
        }
        .task(id: [haltestelle, ziel]) {
            (liste, fehlt) = (nil, false)
            guard let halt = haltestelle else { return }
            while !Task.isCancelled {
                let neu = if let ziel { await Abfahrt.abrufen(halt, nach: ziel) } else { await Abfahrt.abrufen(halt) }
                if let neu { liste = neu }
                fehlt = neu == nil
                // Die Verbindungssuche rechnet mehr; der Dienst gehört Freiwilligen.
                try? await Task.sleep(for: .seconds(ziel == nil ? 60 : 120))
            }
        }
    }

    private func zeile(_ a: Abfahrt, _ jetzt: Date) -> some View {
        let minuten = Int((a.zeit.timeIntervalSince(jetzt) / 60).rounded())
        let spaet = Int((a.zeit.timeIntervalSince(a.plan) / 60).rounded())
        return HStack(spacing: u) {
            Text(a.linie.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)).schrift(u, 1.6, .heavy).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .frame(width: 6 * u, height: 2.6 * u)
                .background(RoundedRectangle(cornerRadius: 0.6 * u)
                    .fill(a.farbe.flatMap { UInt32($0, radix: 16) }.map { Color(hex: $0) } ?? Color(hex: 0x39496B)))
            if let an = a.ankunft {
                let umstieg = a.umstiege > 0 ? " · " + (a.weiter.isEmpty ? "\(a.umstiege)× umsteigen" : "dann " + a.weiter.joined(separator: ", ")) : ""
                Text("an " + an.formatted(.dateTime.hour().minute()) + umstieg).schrift(u, 1.6).lineLimit(1).strikethrough(a.faelltAus)
            } else {
                Text(a.ziel).schrift(u, 1.6).lineLimit(1).strikethrough(a.faelltAus)
            }
            Spacer(minLength: 0)
            if a.faelltAus {
                Text("fällt aus").schrift(u, 1.6, .bold).foregroundStyle(Theme.rot)
            } else {
                if spaet > 0 { Text("+\(spaet)").schrift(u, 1.4, .bold).foregroundStyle(Theme.rot) }
                let uhr = a.zeit.formatted(.dateTime.hour().minute())
                let bald = minuten <= 0 ? "jetzt" : minuten < 60 ? "\(minuten) min" : uhr
                if uhrzeit && bald != uhr {
                    Text(bald).schrift(u, 1.4).foregroundStyle(Theme.gedimmt).monospacedDigit()
                }
                Text(uhrzeit ? uhr : bald).schrift(u, 1.7, .bold).monospacedDigit()
            }
        }
        .frame(height: 3.2 * u)
    }
}

/// Haltestelle oder Zielort suchen und wählen.
struct HaltestellenWahl: View {
    var hinweis: String
    var orte = false
    var waehlen: (Abfahrt.Halt) -> Void
    @State private var text = ""
    @State private var treffer: [Abfahrt.Halt] = []
    @State private var meldung = ""

    var body: some View {
        TextField("Suche", text: $text, prompt: Text(hinweis)).onSubmit(suchen)
        Button("Suchen", action: suchen)
        if !meldung.isEmpty { Text(meldung).foregroundStyle(.secondary) }
        ForEach(treffer.prefix(8)) { h in
            Button("\(h.name) (\(h.gebiet))") {
                waehlen(h)
                treffer = []
            }
            .buttonStyle(.link)
        }
    }

    private func suchen() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        meldung = "suche …"
        Task {
            treffer = await Abfahrt.suchen(t, orte: orte)
            meldung = treffer.isEmpty ? "Nichts gefunden" : ""
        }
    }
}
