import AppKit
import SwiftUI

/// Was ein Antippen öffnet, wenn eine Kachel selbst nichts damit anfängt. Ein Ziel ist eine Web- oder
/// Systemadresse, „app:<Kennung>“ oder der Pfad zu einer App, einer Datei oder einem Ordner.
enum Oeffnen {
    @MainActor static func standard(_ kachel: Kachel) -> String? {
        // Alle eingebauten reagieren selbst auf Antippen.
        Plugins.fuer(kachel.typ)?.ziel(kachel.typ.rawValue)
    }

    /// Eigene Wahl der Kachel vor dem Standard; leer heißt: nichts öffnen.
    @MainActor static func ziel(_ kachel: Kachel) -> String? {
        guard let eigenes = kachel.oeffnet else { return standard(kachel) }
        return eigenes.isEmpty ? nil : eigenes
    }

    static func name(_ ziel: String) -> String {
        if ziel.hasPrefix("app:") {
            let kennung = String(ziel.dropFirst(4))
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: kennung)?.deletingPathExtension().lastPathComponent ?? kennung
        }
        if ziel.hasPrefix("/") { return URL(fileURLWithPath: ziel).deletingPathExtension().lastPathComponent }
        if ziel.hasPrefix("x-apple.systempreferences:") { return "Systemeinstellungen" }
        return URL(string: ziel)?.host ?? ziel
    }

    @MainActor static func ausfuehren(_ ziel: String) {
        guard !Sperre.aktiv else { return }
        if ziel.hasPrefix("app:") {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: String(ziel.dropFirst(4))) else { return }
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        } else if ziel.hasPrefix("/") {
            NSWorkspace.shared.open(URL(fileURLWithPath: ziel))
        } else if let url = URL(string: ziel), url.scheme != nil {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Tippt man neben die Bedienelemente einer Kachel, öffnet sich ihr Ziel; eigene Tipp-Flächen haben Vorrang.
struct Antippen: ViewModifier {
    @Environment(ConfigStore.self) private var store
    var kachel: Kachel

    func body(content: Content) -> some View {
        if let ziel = Oeffnen.ziel(kachel) {
            content.contentShape(Rectangle()).onTapGesture { Oeffnen.ausfuehren(ziel) }
        } else {
            content
        }
    }
}
