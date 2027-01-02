import TouchDeckKit

/// Sammel-Plugin: Was direkt vom Mac kommt. Jeder Teil behält seine Kennung, seinen Schalter und seine Einstellungen.
final class ZeitErweiterung: TouchDeckPlugin {
    override var kennung: String { "zeit" }
    override var name: String { "Uhr und Timer" }
    override var teile: [TouchDeckPlugin] {
        [UhrErweiterung(), TimerErweiterung()]
    }
}

@_cdecl("touchDeckSchnittstelle_ZeitPlugin")
public func touchDeckSchnittstelle() -> Int32 { 9 }

@MainActor @_cdecl("touchDeck_ZeitPlugin")
public func touchDeckPlugin() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(ZeitErweiterung()).toOpaque()
}
