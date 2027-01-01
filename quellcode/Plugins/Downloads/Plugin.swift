import SwiftUI
import TouchDeckKit

final class DownloadsErweiterung: TouchDeckPlugin {
    override var kennung: String { "downloads" }
    override var name: String { "Downloads" }
    override var grundstock: Bool { true }
    override var freigaben: Set<String> { ["downloads"] }
    override var kacheln: [KachelArt] { [KachelArt(typ: "downloads", name: "Downloads", breite: 8, hoehe: 9, gruppe: .mac)] }
    override func kachel(_ typ: String, _ daten: KachelDaten) -> AnyView { AnyView(DownloadsKachel(daten: daten)) }
    override func kachelEinstellungen(_ typ: String, _ daten: Binding<KachelDaten>) -> AnyView {
        AnyView(Section("Verhalten") { Text("Antippen öffnet, gedrückt halten zeigt die Datei im Finder.").foregroundStyle(.secondary) })
    }
    override func ziel(_ typ: String) -> String? { NSHomeDirectory() + "/Downloads" }
}

@_cdecl("touchDeckSchnittstelle_DownloadsPlugin")
public func touchDeckSchnittstelle() -> Int32 { 6 }

@MainActor @_cdecl("touchDeck_DownloadsPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(DownloadsErweiterung()).toOpaque()
}
