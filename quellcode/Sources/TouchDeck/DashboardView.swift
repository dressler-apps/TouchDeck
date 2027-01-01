import SwiftUI

/// Die Bausteine des Layouts füllen das Fenster.
struct DashboardView: View {
    var store: ConfigStore
    var verbindungen: Verbindungen
    var tastatur: Tastatur
    var editor: LayoutEditor
    var zuweisung = SQZuweisung()
    var vollbild = Vollbild()
    @State private var regler = SQReglerFenster()
    /// Für Standbilder ohne Animation.
    var standbild = false
    /// Meldet das Format des gezeigten Layouts, damit das Fenster passt.
    var format: (String) -> Void = { _ in }

    var body: some View {
        GeometryReader { g in
            let hochkant = store.gezeigt.istHochkant
            // Hochkant ist die Breite so viele Spalten breit wie quer der Teil neben den Tasten.
            let u = hochkant
                ? min(g.size.height / 250, g.size.width / (100 * 8 / 3 * CGFloat(Raster.nebenTasten) / CGFloat(Raster.spalten)))
                : min(g.size.height / 100, g.size.width / (100 * 8 / 3))
            let animiert = store.config.animationen && !standbild
            // Beim Bearbeiten bekommen Panel und Leiste nur, was sie brauchen; die Oberfläche füllt den ganzen Rest,
            // auch wenn sich ihr Seitenverhältnis dabei etwas verschiebt. Schrift und Abstände folgen der engeren Seite.
            let panel: CGFloat = editor.aktiv ? min(340, g.size.width * 0.36) : 0
            let leiste: CGFloat = editor.aktiv ? 48 : 0
            let feld = CGSize(width: g.size.width - panel, height: g.size.height - leiste)
            let faktor = min(feld.width / g.size.width, feld.height / g.size.height)
            // Hochkant steht das Panel links: Am rechten Rand ragen seine Aufklappmenüs über den Bildschirm hinaus,
            // und auf dem Touch-Monitor schiebt macOS sie dann aus dem Bild.
            let feldX = hochkant ? g.size.width - feld.width : 0
            ZStack(alignment: .topLeading) {
                Hintergrund(animiert: animiert)
                links(u * faktor, feld.width)
                    .environment(\.u, u * faktor)
                    .frame(width: feld.width, height: feld.height)
                    .overlay {
                        if editor.aktiv { Rectangle().strokeBorder(Theme.orange, lineWidth: 2).allowsHitTesting(false) }
                    }
                    // Darüber die Leiste, nahe bei den Knöpfen der Titelleiste.
                    .offset(x: feldX, y: leiste)
                if editor.aktiv {
                    Panel()
                        .frame(width: panel, height: g.size.height)
                        .offset(x: hochkant ? 0 : feld.width)
                    EditorLeiste()
                        .frame(width: feld.width, height: leiste)
                        .offset(x: feldX)
                }
            }
            .environment(\.u, u)
            .environment(store)
            .environment(verbindungen)
                .environment(tastatur)
            .environment(editor)
            .environment(tastatur.fenster)
            .environment(verbindungen.sq.ansicht)
            .environment(zuweisung)
            .environment(regler)
            .environment(verbindungen.sq)
            .environment(\.moduleAus, store.config.moduleAus)
            .foregroundStyle(Theme.text)
        }
        .ignoresSafeArea()
        .onChange(of: store.gezeigt.format ?? "8:3", initial: true) { _, f in format(f) }
        // Erst nach einer Weile umbauen, damit bei kurzen Aussetzern nichts springt; zurück geht es sofort.
        .task(id: verbindungen.sq.verbunden) {
            store.pultFehlt = false
            guard !verbindungen.sq.verbunden, !standbild else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { store.pultFehlt = true }
        }
    }

    private func links(_ u: CGFloat, _ breite: CGFloat) -> some View {
        RasterView()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.config.grundLayout.seitenzahl > 1 { Seitennavigation() }
            }
            // Ein Hinweis für alles; er nimmt sich eigenen Platz und verdeckt nichts.
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if vollbild.aktiv && !editor.aktiv { VollbildLeiste(vollbild: vollbild) }
                    Verbindungshinweis(config: store.config, sq: verbindungen.sq)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Radwischen { tastatur.blaettern($0) })
            // Neben dem Tastenfeld, damit der Finger ihn nicht verdeckt.
            .overlay(alignment: .trailing) {
                let tasten = store.gezeigt.bausteine.first { $0.kachel.typ == .tasten }
                let neben = tasten.map { $0.x >= 8 ? CGFloat(store.gezeigt.spalten - $0.x) / CGFloat(store.gezeigt.spalten) : 0 } ?? 0
                Group {
                    if let kanal = regler.kanal { SQReglerAnzeige(kanal: kanal, partner: regler.partner, weg: regler.weg) }
                    if let r = tastatur.lautregler { LautstaerkeAnzeige(farbe: r.regler.farbe, name: r.regler.name, wert: r.wert) }
                }
                .padding(.trailing, neben * breite)
            }
            .overlay(alignment: .bottom) {
                if let fehler = store.fehler {
                    Text("⚠ \(fehler)")
                        .schrift(u, 1.8, .bold)
                        .padding(.horizontal, 2 * u).padding(.vertical, 0.6 * u)
                        .background(Capsule().fill(Theme.rot.opacity(0.9)))
                        .padding(.bottom, 0.6 * u)
                }
            }
    }
}

/// Sagt einmal, was nicht verbunden ist, und baut auf Wunsch sofort neu auf.
/// Verschwindet von selbst oder per ✕ und kommt erst nach dem nächsten Abbruch wieder.
struct Verbindungshinweis: View {
    @Environment(\.u) private var u
    var config: Config
    var sq: SQ
    /// Kurze Unterbrechungen und der Start sollen nichts aufblitzen lassen.
    @State private var sqFehlt = false
    @State private var fehlen: [String: Bool] = [:]

    var body: some View {
        HStack(spacing: 2 * u) {
            if sqFehlt && !sq.verbunden {
                hinweis("Mischpult nicht verbunden", sq.meldung, weg: { sqFehlt = false }) { sq.neuVerbinden() }
            }
            ForEach(offen, id: \.kennung) { p in
                if fehlen[p.kennung] == true, let h = p.hinweis {
                    hinweis(h.titel, h.grund, weg: { fehlen[p.kennung] = false }) { h.neu() }
                }
            }
        }
        .task(id: sq.verbunden) { await warten($sqFehlt, !sq.verbunden && !config.sqAdresse.isEmpty) }
        .task(id: offen.map(\.kennung)) {
            let fehlt = offen.map(\.kennung)
            var neu = Dictionary(uniqueKeysWithValues: fehlt.map { ($0, false) })
            fehlen = neu
            guard !fehlt.isEmpty else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            for kennung in fehlt { neu[kennung] = true }
            fehlen = neu
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { fehlen = [:] }
        }
    }

    /// Plugins, bei denen gerade etwas nicht verbunden ist.
    private var offen: [TouchDeckPlugin] {
        Plugins.geladen.values.filter { config.aktiv(Modul(rawValue: $0.kennung)) && $0.hinweis != nil }.sorted { $0.kennung < $1.kennung }
    }

    private func warten(_ fehlt: Binding<Bool>, _ ohne: Bool) async {
        fehlt.wrappedValue = false
        guard ohne else { return }
        try? await Task.sleep(for: .seconds(4))
        guard !Task.isCancelled else { return }
        fehlt.wrappedValue = true
        try? await Task.sleep(for: .seconds(12))
        if !Task.isCancelled { fehlt.wrappedValue = false }
    }

    private func hinweis(_ titel: String, _ grund: String, weg: @escaping () -> Void, _ neu: @escaping () -> Void) -> some View {
        HStack(spacing: 1.4 * u) {
            Image(systemName: "bolt.horizontal.circle").font(.system(size: 2.4 * u, weight: .bold))
            Text(titel).schrift(u, 1.9, .bold)
            Text(grund).schrift(u, 1.6).opacity(0.8)
            Button(action: neu) {
                Text("Jetzt verbinden").schrift(u, 1.7, .bold)
                    .padding(.horizontal, 1.6 * u).frame(height: 4 * u)
                    .background(Capsule().fill(.black.opacity(0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            Button(action: weg) {
                Image(systemName: "xmark").font(.system(size: 2 * u, weight: .bold))
                    .frame(width: 4 * u, height: 4 * u)
                    .background(Circle().fill(.black.opacity(0.35)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hinweis schließen")
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.leading, 2 * u).padding(.trailing, 0.6 * u).padding(.vertical, 0.4 * u)
        .background(Capsule().fill(Theme.rot.opacity(0.85)))
        .padding(.top, 0.6 * u)
    }
}
