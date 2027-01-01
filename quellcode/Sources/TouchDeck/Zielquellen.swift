import Foundation

@MainActor
enum Zielquellen {
    /// Kennung eines Kanals in der Auswahl.
    static func kanalID(_ art: SQArt, _ nummer: Int) -> String { "\(art.rawValue):\(nummer)" }

    static func kanal(_ id: String) -> (art: SQArt, nummer: Int)? {
        let teile = id.split(separator: ":")
        guard teile.count == 2, let art = SQArt(rawValue: String(teile[0])), let n = Int(teile[1]) else { return nil }
        return (art, n)
    }

    static func sqKanaele(_ sq: SQ, arten: [SQArt], titel: String) -> Zielliste {
        var ziele: [Ziel] = []
        for art in arten {
            for n in 1...art.anzahl {
                let name = sq.name(art, n)
                ziele.append(Ziel(id: kanalID(art, n), name: name, unter: art == .lr ? "LR" : "\(art.name) \(n)",
                                  gruppe: art.name, ort: art.rawValue, symbol: "slider.vertical.3", farbe: sq.farbe(art, n)))
            }
        }
        let orte = arten.map { Zielort(id: $0.rawValue, name: $0.name, abschnitt: "Kanäle") }
        return Zielliste(art: "sq", titel: titel, ziele: ziele, orte: orte, gruppen: arten.map(\.name))
    }

    /// Installierte Programme; Unterordner eine Ebene tief.
    static func installiert() -> [String] {
        let fm = FileManager.default
        var pfade: Set<String> = []
        func lesen(_ ordner: String, tiefer: Bool) {
            for name in (try? fm.contentsOfDirectory(atPath: ordner)) ?? [] where !name.hasPrefix(".") {
                let pfad = ordner + "/" + name
                if name.hasSuffix(".app") { pfade.insert(pfad) } else if tiefer { lesen(pfad, tiefer: false) }
            }
        }
        for ordner in ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"] { lesen(ordner, tiefer: true) }
        return Array(pfade)
    }

    static func programme(_ pfade: [String], laufend: Set<String>, andere: @escaping () -> String?) -> Zielliste {
        let ziele = pfade.map { pfad in
            let laeuft = laufend.contains(pfad)
            return Ziel(id: pfad, name: ((pfad as NSString).lastPathComponent as NSString).deletingPathExtension,
                        gruppe: "Programme", ort: laeuft ? "laufend" : "", stand: laeuft ? "läuft" : "", datei: pfad)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var l = Zielliste(art: "programm", titel: "Programm wählen", ziele: ziele,
                          orte: [Zielort(id: "laufend", name: "Laufende")], gruppen: ["Programme"])
        l.andere = andere
        return l
    }
}
