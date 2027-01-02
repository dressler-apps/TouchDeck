import AppKit
import SwiftUI
import TouchDeckKit

/// Teams lässt sich nur über seine Tastenkürzel bedienen; den Zustand verrät es dabei nicht.
enum TeamsAktion: String, CaseIterable {
    case mute, kamera, auflegen

    var name: String {
        switch self {
        case .mute: "Mikrofon an/aus"
        case .kamera: "Kamera an/aus"
        case .auflegen: "Auflegen"
        }
    }

    var symbol: String {
        switch self {
        case .mute: "mic.fill"
        case .kamera: "video.fill"
        case .auflegen: "phone.down.fill"
        }
    }

    /// Tastencodes von ⇧⌘M, ⇧⌘O, ⇧⌘H.
    var taste: UInt16 {
        switch self {
        case .mute: 46
        case .kamera: 31
        case .auflegen: 4
        }
    }

    /// Teams muss vorn sein, sonst kommt das Kürzel nicht an; danach zurück.
    @MainActor func senden() async -> Bool {
        guard !Sperre.aktiv else { return false }
        guard let teams = NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.teams2").first else {
            Wirt.melden("Teams läuft nicht.")
            return false
        }
        let davor = NSWorkspace.shared.frontmostApplication
        teams.activate()
        try? await Task.sleep(for: .milliseconds(350))
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == teams.processIdentifier,
              Wirt.kuerzelSenden(taste, NSEvent.ModifierFlags([.command, .shift]).rawValue) else { return false }
        try? await Task.sleep(for: .milliseconds(150))
        if self != .auflegen, davor?.processIdentifier != teams.processIdentifier { davor?.activate() }
        return true
    }
}

final class TeamsErweiterung: TouchDeckPlugin {
    override var kennung: String { "teams" }
    override var name: String { "Microsoft Teams" }
    override var tasten: [TastenArt] { [TastenArt(typ: "teams", name: "Teams", symbol: "video.fill")] }

    private func aktion(_ daten: TasteDaten) -> TeamsAktion? { daten.ziel.flatMap(TeamsAktion.init) }

    override func tasteNeu(_ typ: String) -> TasteDaten { TasteDaten(ziel: TeamsAktion.mute.rawValue) }

    override func tasteBild(_ typ: String, _ daten: TasteDaten) -> TasteBild {
        let a = aktion(daten)
        return TasteBild(symbol: a?.symbol ?? "questionmark", farbe: a == .auflegen ? Theme.rot : Theme.violett, titel: daten.titel ?? a?.name)
    }

    override func tasteAusfuehren(_ typ: String, _ daten: TasteDaten) async -> Bool {
        guard let a = aktion(daten) else { return true }
        return await a.senden()
    }

    override func tasteEinstellungen(_ typ: String, _ daten: Binding<TasteDaten>) -> AnyView {
        AnyView(Picker("Aktion", selection: Binding { daten.wrappedValue.ziel ?? "" } set: { daten.wrappedValue.ziel = $0 }) {
            ForEach(TeamsAktion.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
        })
    }

    override func tasteKurz(_ typ: String, _ daten: TasteDaten) -> String { "Teams: \(aktion(daten)?.name ?? "?")" }
}

@_cdecl("touchDeckSchnittstelle_TeamsPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_TeamsPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(TeamsErweiterung()).toOpaque()
}
