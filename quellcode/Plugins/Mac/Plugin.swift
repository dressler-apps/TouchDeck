import TouchDeckKit

/// Sammel-Plugin: Was direkt vom Mac kommt. Jeder Teil behält seine Kennung, seinen Schalter und seine Einstellungen.
final class MacErweiterung: TouchDeckPlugin {
    override var kennung: String { "mac" }
    override var name: String { "Mac" }
    override var teile: [TouchDeckPlugin] {
        [MesswerteErweiterung(), AkkuErweiterung(), SpeicherErweiterung(), ProgrammeErweiterung(), TonErweiterung(), DownloadsErweiterung(), ZwischenablageErweiterung()]
    }
}

@_cdecl("touchDeckSchnittstelle_MacPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_MacPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(MacErweiterung()).toOpaque()
}
