import AppKit
import SwiftUI
import Testing
@testable import TouchDeck

/// Zieht in einem Fenster außerhalb des Bildschirms mit künstlichen Mausereignissen; die echte Maus bleibt, wo sie ist.
@MainActor @Test func wischenWechseltDieSeite() throws {
    let store = ConfigStore(datei: FileManager.default.temporaryDirectory.appending(path: "wisch-\(UUID().uuidString)/config.json"))
    let uhr = Baustein(x: 0, y: 0, w: 24, h: 20, kachel: Kachel(typ: .uhr))
    store.aendern { c in
        var l = Layout(name: "W", bausteine: [uhr], tasten: [[:]])
        l.weitere = [Seite(bausteine: [], tasten: [:]), Seite(bausteine: [uhr], tasten: [:])]
        c.layouts = [l]
        c.aktivesLayout = l.id
    }
    let messwerte = Verbindungen(store: store)
    let ansicht = NSHostingView(rootView: DashboardView(store: store, verbindungen: messwerte, 
                                                        tastatur: Tastatur(store: store, sq: messwerte.sq),
                                                        editor: LayoutEditor(store: store), standbild: true))
    let fenster = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1520, height: 570), styleMask: [.borderless], backing: .buffered, defer: false)
    fenster.contentView = ansicht
    fenster.orderBack(nil)
    defer { fenster.orderOut(nil) }
    func warten() { RunLoop.main.run(until: Date() + 0.15) }
    func ziehen(von: CGFloat, nach: CGFloat) throws {
        let schritte = [(NSEvent.EventType.leftMouseDown, von)]
            + (1...8).map { (NSEvent.EventType.leftMouseDragged, von + (nach - von) * CGFloat($0) / 8) }
            + [(.leftMouseUp, nach)]
        for (art, x) in schritte {
            let e = try #require(NSEvent.mouseEvent(with: art, location: NSPoint(x: x, y: 285), modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fenster.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            fenster.sendEvent(e)
            RunLoop.main.run(until: Date() + 0.02)
        }
        warten()
    }
    warten()
    // Auf einem Modul: nach links zur zweiten Seite.
    try ziehen(von: 700, nach: 200)
    #expect(store.config.aktiveSeite == 1)
    // Auf der leeren Fläche weiter und wieder zurück.
    try ziehen(von: 700, nach: 200)
    #expect(store.config.aktiveSeite == 2)
    try ziehen(von: 200, nach: 700)
    #expect(store.config.aktiveSeite == 1)
    // Ein kurzes Zucken ist kein Wischen.
    try ziehen(von: 400, nach: 430)
    #expect(store.config.aktiveSeite == 1)
}
