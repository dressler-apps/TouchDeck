import AppKit
import Observation
import SwiftUI
import TouchDeckKit

/// Zeilen, so viele wie in die Höhe passen.
private struct Zeilen<Element: Identifiable, Zeile: View>: View {
    @Environment(\.u) private var u
    var elemente: [Element]
    var hoehe: CGFloat = 4
    @ViewBuilder var zeile: (Element) -> Zeile

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0.4 * u) {
                ForEach(elemente.prefix(max(Int(g.size.height / ((hoehe + 0.4) * u)), 0))) { e in
                    zeile(e).padding(.horizontal, 0.8 * u).frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: hoehe * u)
                        .background(RoundedRectangle(cornerRadius: u).fill(.white.opacity(0.06)))
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

// MARK: - Downloads

struct Download: Identifiable, Equatable, Sendable {
    var url: URL
    var zeit: Date
    var id: String { url.path }

    /// Neueste zuerst; noch ladende Dateien fehlen. `nil`: Ordner nicht lesbar.
    static func lesen(_ ordner: URL) -> [Download]? {
        let schluessel: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        guard let dateien = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: schluessel,
                                                                           options: .skipsHiddenFiles) else { return nil }
        return Array(dateien.filter { !["crdownload", "download", "part"].contains($0.pathExtension.lowercased()) }
            .map { url in
                let w = try? url.resourceValues(forKeys: Set(schluessel))
                return Download(url: url, zeit: w?.addedToDirectoryDate ?? w?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.zeit > $1.zeit }
            .prefix(20))
    }
}

struct DownloadsKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    @State private var dateien: [Download]? = []

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.6 * u) {
                Ueberschrift(text: daten.titel ?? "Downloads")
                if dateien == nil {
                    Text("Keine Freigabe für den Ordner „Downloads“").schrift(u, 1.7).foregroundStyle(Theme.gedimmt)
                } else if dateien?.isEmpty == true {
                    Text("Der Ordner ist leer").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                }
                Zeilen(elemente: dateien ?? []) { d in
                    HStack(spacing: u) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: d.url.path)).resizable().frame(width: 3 * u, height: 3 * u)
                        Text(d.url.lastPathComponent).schrift(u, 1.6).lineLimit(1).truncationMode(.middle)
                    }
                    .onTapGesture { if !Sperre.aktiv { NSWorkspace.shared.open(d.url) } }
                    .onLongPressGesture { if !Sperre.aktiv { NSWorkspace.shared.activateFileViewerSelecting([d.url]) } }
                }
            }
        }
        .task {
            let ordner = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            while !Task.isCancelled {
                dateien = await Task.detached { Download.lesen(ordner) }.value
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}
