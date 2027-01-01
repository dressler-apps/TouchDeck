import AppKit
import SwiftUI

/// Eine Zeile, die das gewählte Ziel zeigt und beim Antippen die Auswahl öffnet.
struct ZielZeile: View {
    var titel: String
    var wert: String
    var waehlen: @MainActor () -> Void

    var body: some View {
        LabeledContent(titel) {
            Button { Dialog.nachher(waehlen) } label: {
                HStack(spacing: 4) {
                    Text(wert).lineLimit(1)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Farbtupfer; dieselbe Wahl für alle Module.
struct Farbwahl: View {
    @Binding var farbe: String?
    var ohne = "Standard"
    private static let namen = ["cyan", "violett", "orange", "pink", "gruen", "blau", "gold", "rot"]

    var body: some View {
        VStack(alignment: .leading) {
            Text("Farbe")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], alignment: .leading, spacing: 6) {
                tupfer(nil)
                ForEach(Self.namen, id: \.self) { tupfer($0) }
            }
            Text(farbe.map { $0 == "gruen" ? "grün" : $0 } ?? ohne).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tupfer(_ name: String?) -> some View {
        Button { farbe = name } label: {
            ZStack {
                if let name { Circle().fill(Theme.farbe(name)) }
                else { Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 2, dash: [3, 3])) }
                if farbe == name { Circle().strokeBorder(.white, lineWidth: 3) }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Kanal, Stereo-Partner und Ziel; gleich für Tasten und Module.
struct KanalFelder: View {
    @Environment(SQ.self) private var sq
    @Environment(ConfigStore.self) private var store
    @Binding var art: SQArt
    @Binding var nummer: Int
    @Binding var zweiter: Int?
    var aux: Binding<Int>?
    var arten = SQArt.allCases.filter(\.hatPegel)
    /// Was „kein Aux“ heißt.
    var hauptweg = "Hauptfader"
    /// Schalter „folgt der Taste Kanal wählen“; ohne ihn gilt immer der feste Kanal.
    var gewaehlt: Binding<Bool>?

    var body: some View {
        if let gewaehlt { Toggle("Gewählter Kanal (Sel)", isOn: gewaehlt) }
        let fest = gewaehlt?.wrappedValue != true
        if fest { ZielZeile(titel: "Kanal", wert: sq.name(art, nummer)) {
            guard let id = ZielWahl.waehlen(store, vorher: [Zielquellen.kanalID(art, nummer)], {
                Zielquellen.sqKanaele(sq, arten: arten, titel: "Kanal wählen")
            })?.first, let k = Zielquellen.kanal(id) else { return }
            if k.art != art { zweiter = nil; aux?.wrappedValue = 0 }
            art = k.art
            nummer = k.nummer
        } }
        if fest && art != .lr { SQZweiterKanal(sq: sq, art: art, erster: nummer, zweiter: $zweiter) }
        if let aux, art.hatSends {
            Picker("Regelt", selection: aux) {
                Text(hauptweg).tag(0)
                ForEach(1...16, id: \.self) { Text(sq.zielName($0)).tag($0) }
            }
        }
    }
}

/// Aufnahme eines Tastenkürzels im Panel.
struct KuerzelAufnahme: NSViewRepresentable {
    var kuerzel: Kuerzel?
    var geaendert: (Kuerzel) -> Void

    func makeNSView(context: Context) -> KuerzelFeld {
        let feld = KuerzelFeld(vorgabe: kuerzel)
        feld.geaendert = geaendert
        return feld
    }

    func updateNSView(_ feld: KuerzelFeld, context: Context) {
        feld.geaendert = geaendert
        feld.zeigen(kuerzel)
    }
}

/// Mehrzeiliger Text ohne automatische Ersetzungen, denn er wird genau so getippt.
struct RohText: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let rahmen = NSTextView.scrollableTextView()
        if let feld = rahmen.documentView as? NSTextView {
            feld.isRichText = false
            feld.isAutomaticQuoteSubstitutionEnabled = false
            feld.isAutomaticDashSubstitutionEnabled = false
            feld.isAutomaticTextReplacementEnabled = false
            feld.font = .systemFont(ofSize: 14)
            feld.delegate = context.coordinator
            feld.string = text
        }
        return rahmen
    }

    func updateNSView(_ rahmen: NSScrollView, context: Context) {
        context.coordinator.text = $text
        if let feld = rahmen.documentView as? NSTextView, feld.string != text { feld.string = text }
    }

    func makeCoordinator() -> Koordinator { Koordinator(text: $text) }

    final class Koordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            if let feld = notification.object as? NSTextView { text.wrappedValue = feld.string }
        }
    }
}
