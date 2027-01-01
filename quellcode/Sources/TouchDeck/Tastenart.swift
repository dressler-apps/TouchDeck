/// Was sich auf eine Taste oder in eine Sequenz legen lässt; Plugins bringen eigene Arten mit.
struct Tastenart: RawRepresentable, Hashable, Identifiable, Sendable {
    let rawValue: String
    var id: String { rawValue }

    static let ha = Tastenart(rawValue: "ha"), sq = Tastenart(rawValue: "sq"), programm = Tastenart(rawValue: "programm")
    static let datei = Tastenart(rawValue: "datei"), adresse = Tastenart(rawValue: "adresse"), kuerzel = Tastenart(rawValue: "kuerzel")
    static let text = Tastenart(rawValue: "text"), mehrfach = Tastenart(rawValue: "mehrfach"), spotify = Tastenart(rawValue: "spotify")
    static let medien = Tastenart(rawValue: "medien"), layout = Tastenart(rawValue: "layout"), ordner = Tastenart(rawValue: "ordner")
    static let seiteZurueck = Tastenart(rawValue: "seiteZurueck"), seiteVor = Tastenart(rawValue: "seiteVor")
    static let pause = Tastenart(rawValue: "pause")

    private static let eingebaut: [Tastenart: (name: String, symbol: String)] = [
        .ha: ("Home Assistant", "house.fill"), .sq: ("SQ-Mischpult", "slider.vertical.3"), .programm: ("Programm", "app.fill"),
        .datei: ("Datei oder Ordner", "doc.fill"), .adresse: ("Webseite", "globe"), .kuerzel: ("Tastenkürzel", "keyboard"),
        .text: ("Text einfügen", "text.cursor"), .mehrfach: ("Sequenz", "square.stack.3d.up.fill"),  .medien: ("Medien", "playpause.fill"), .layout: ("Layout wechseln", "rectangle.3.group.fill"),
        .ordner: ("Tastenordner", "folder.fill"), .seiteZurueck: ("Seite zurück", "chevron.left"),
        .seiteVor: ("Seite vor", "chevron.right"), .pause: ("Pause", "pause.circle"),
    ]
    /// Gewohnte Reihenfolge im Menü; unbekannte Arten von Plugins folgen nach „Teams“.
    private static let reihenfolge = ["ha", "sq", "programm", "datei", "adresse", "kuerzel", "text", "mehrfach", "spotify", "medien",
                                      "teams", "layout", "ordner", "seiteZurueck", "seiteVor", "pause"]

    static var allCases: [Tastenart] {
        let fremd = Verzeichnis.tasten.map(\.typ)
        let da = Set(eingebaut.keys.map(\.rawValue)).union(fremd)
        var folge = reihenfolge
        folge.insert(contentsOf: fremd.filter { !reihenfolge.contains($0) }, at: folge.firstIndex(of: "layout")!)
        return folge.filter(da.contains).map(Tastenart.init(rawValue:))
    }

    var name: String { Self.eingebaut[self]?.name ?? Verzeichnis.taste(rawValue)?.art.name ?? rawValue }
    var symbol: String { Self.eingebaut[self]?.symbol ?? Verzeichnis.taste(rawValue)?.art.symbol ?? "questionmark" }

    /// Für eine Taste bzw. für einen Schritt einer Sequenz.
    static func angebot(schritt: Bool) -> [Tastenart] {
        allCases.filter { schritt ? ![.mehrfach, .ordner, .seiteVor, .seiteZurueck].contains($0) : $0 != .pause }
    }

    init(rawValue: String) { self.rawValue = rawValue }

    init?(_ art: Taste.Art) {
        switch art {
        case .haGruppe, .thermostat: self = .ha
        case .zurueck: return nil
        default: self.init(rawValue: art.rawValue)
        }
    }
}
